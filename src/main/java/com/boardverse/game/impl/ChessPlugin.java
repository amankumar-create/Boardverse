package com.boardverse.game.impl;

import com.boardverse.game.GamePlugin;
import com.boardverse.game.IllegalMoveException;
import com.boardverse.game.StateUtil;
import org.springframework.stereotype.Component;

import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

/**
 * Chess — full legal rules, server-authoritative, no external library.
 *
 * <p>Seat 0 plays White, seat 1 plays Black. Move payload:
 * {@code {"from":"e2","to":"e4"}} with optional {@code "promotion":"q"|"r"|"b"|"n"}
 * (defaults to queen). State carries the position as FEN plus everything the
 * renderer needs so Dart never re-implements chess rules:
 * {@code fen, legalMoves} (map from-square -> list of {to, promotion?} for the
 * side to move), {@code lastMove {from,to}}, {@code check}, {@code status}
 * (playing|check|checkmate|stalemate|draw), {@code capturedByWhite/Black}
 * (piece letters captured), {@code moves} (UCI history) and
 * {@code positionHistory} (for threefold repetition).
 *
 * <p>Rules covered: all piece movement, captures, check evasion, castling
 * (rights, empty squares, not out of/through/into check), en passant,
 * promotion, checkmate, stalemate, insufficient material, fifty-move and
 * threefold-repetition draws.
 *
 * <p>Bot: negamax alpha-beta (depth 3) over material + piece-square tables,
 * captures ordered MVV-LVA first. Always returns a legal move.
 */
@Component
public class ChessPlugin implements GamePlugin {

    static final String START_FEN = "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1";

    @Override public String id() { return "chess"; }
    @Override public String name() { return "Chess"; }
    @Override public String description() { return "The royal game. Full rules — castling, en passant, promotion. Checkmate wins."; }
    @Override public String icon() { return "♞"; }
    @Override public int minPlayers() { return 2; }
    @Override public int maxPlayers() { return 2; }

    @Override
    public Map<String, Object> initialState(List<String> playerIds) {
        Map<String, Object> state = StateUtil.baseState(playerIds);
        Position pos = Position.fromFen(START_FEN);
        state.put("moves", new ArrayList<String>());
        state.put("positionHistory", new ArrayList<>(List.of(pos.key())));
        state.put("capturedByWhite", new ArrayList<String>());
        state.put("capturedByBlack", new ArrayList<String>());
        state.put("lastMove", null);
        state.put("lastEvent", "White to move");
        refreshDerived(state, pos);
        return state;
    }

    @Override
    public void applyMove(Map<String, Object> state, String playerId, Map<String, Object> move) {
        StateUtil.requireTurn(state, playerId);
        String from = StateUtil.stringMove(move, "from").toLowerCase();
        String to = StateUtil.stringMove(move, "to").toLowerCase();
        Object promoObj = move.get("promotion");
        char promo = promoObj instanceof String s && !s.isBlank()
                ? Character.toLowerCase(s.charAt(0)) : 'q';
        if ("qrbn".indexOf(promo) < 0) throw new IllegalMoveException("Invalid promotion piece");

        Position pos = Position.fromFen((String) state.get("fen"));
        Move chosen = null;
        for (Move m : pos.legalMoves()) {
            if (squareName(m.from).equals(from) && squareName(m.to).equals(to)
                    && (m.promotion == 0 || m.promotion == promo)) {
                chosen = m;
                break;
            }
        }
        if (chosen == null) {
            throw new IllegalMoveException("Illegal move: " + from + " to " + to);
        }
        applyChosen(state, pos, chosen, playerId);
    }

    /** Shared by human and bot paths once a legal move is chosen. */
    private void applyChosen(Map<String, Object> state, Position pos, Move m, String playerId) {
        boolean white = pos.whiteToMove;
        char captured = pos.capturedBy(m);
        String notation = notation(pos, m);
        pos.apply(m);

        @SuppressWarnings("unchecked")
        List<String> moves = (List<String>) state.get("moves");
        moves.add(m.uci());
        @SuppressWarnings("unchecked")
        List<String> history = (List<String>) state.get("positionHistory");
        history.add(pos.key());
        if (captured != 0) {
            @SuppressWarnings("unchecked")
            List<String> bag = (List<String>) state.get(white ? "capturedByWhite" : "capturedByBlack");
            bag.add(String.valueOf(captured));
        }
        Map<String, Object> last = new LinkedHashMap<>();
        last.put("from", squareName(m.from));
        last.put("to", squareName(m.to));
        state.put("lastMove", last);

        String side = white ? "White" : "Black";
        List<Move> replies = pos.legalMoves();
        boolean inCheck = pos.inCheck(pos.whiteToMove);
        if (replies.isEmpty()) {
            if (inCheck) {
                state.put("status", "checkmate");
                refreshDerived(state, pos);
                StateUtil.finish(state, playerId,
                        side + " played " + notation + " — checkmate! " + side + " wins 🏆");
            } else {
                state.put("status", "stalemate");
                refreshDerived(state, pos);
                StateUtil.finish(state, null, side + " played " + notation + " — stalemate, draw");
            }
            return;
        }
        String drawReason = drawReason(pos, history);
        if (drawReason != null) {
            state.put("status", "draw");
            refreshDerived(state, pos);
            StateUtil.finish(state, null, side + " played " + notation + " — draw (" + drawReason + ")");
            return;
        }
        state.put("status", inCheck ? "check" : "playing");
        state.put("lastEvent", side + " played " + notation + (inCheck ? " — check!" : ""));
        StateUtil.advanceTurn(state);
        refreshDerived(state, pos);
    }

    /** fen, check flag and legalMoves for the side to move (empty when finished). */
    private void refreshDerived(Map<String, Object> state, Position pos) {
        state.put("fen", pos.toFen());
        state.put("check", pos.inCheck(pos.whiteToMove));
        Map<String, Object> legal = new LinkedHashMap<>();
        if (!StateUtil.finished(state)) {
            for (Move m : pos.legalMoves()) {
                @SuppressWarnings("unchecked")
                List<Map<String, Object>> dests = (List<Map<String, Object>>) legal
                        .computeIfAbsent(squareName(m.from), k -> new ArrayList<>());
                Map<String, Object> dest = new LinkedHashMap<>();
                dest.put("to", squareName(m.to));
                if (m.promotion != 0) dest.put("promotion", String.valueOf(m.promotion));
                dests.add(dest);
            }
        }
        state.put("legalMoves", legal);
        if (!state.containsKey("status")) state.put("status", "playing");
    }

    private String drawReason(Position pos, List<String> history) {
        if (pos.halfmove >= 100) return "fifty-move rule";
        String key = pos.key();
        long count = history.stream().filter(key::equals).count();
        if (count >= 3) return "threefold repetition";
        if (insufficientMaterial(pos)) return "insufficient material";
        return null;
    }

    static boolean insufficientMaterial(Position pos) {
        List<Character> pieces = new ArrayList<>();
        for (char c : pos.board) {
            if (c == 0) continue;
            char t = Character.toLowerCase(c);
            if (t == 'p' || t == 'r' || t == 'q') return false;
            if (t != 'k') pieces.add(t);
        }
        // K vs K, K+minor vs K, or K+B vs K+B with bishops on same colour.
        if (pieces.size() <= 1) return true;
        if (pieces.size() == 2 && pieces.get(0) == 'b' && pieces.get(1) == 'b') {
            int colour = -1;
            for (int sq = 0; sq < 64; sq++) {
                if (Character.toLowerCase(pos.board[sq]) == 'b') {
                    int c = (file(sq) + rank(sq)) % 2;
                    if (colour == -1) colour = c;
                    else if (colour != c) return false;
                }
            }
            return true;
        }
        return false;
    }

    /** Short human notation: O-O, exd5, Nf3, e8=Q (no disambiguation). */
    private String notation(Position pos, Move m) {
        char piece = pos.board[m.from];
        char type = Character.toLowerCase(piece);
        if (type == 'k' && Math.abs(file(m.to) - file(m.from)) == 2) {
            return file(m.to) == 6 ? "O-O" : "O-O-O";
        }
        boolean capture = pos.capturedBy(m) != 0;
        StringBuilder sb = new StringBuilder();
        if (type == 'p') {
            if (capture) sb.append((char) ('a' + file(m.from))).append('x');
            sb.append(squareName(m.to));
            if (m.promotion != 0) sb.append('=').append(Character.toUpperCase(m.promotion));
        } else {
            sb.append(Character.toUpperCase(type));
            if (capture) sb.append('x');
            sb.append(squareName(m.to));
        }
        return sb.toString();
    }

    // ------------------------------------------------------------------ bot
    @Override
    public Map<String, Object> botMove(Map<String, Object> state, String playerId) {
        Position pos = Position.fromFen((String) state.get("fen"));
        List<Move> legal = pos.legalMoves();
        if (legal.isEmpty()) throw new IllegalMoveException("No legal moves");
        Move best = null;
        int bestScore = Integer.MIN_VALUE;
        int alpha = -1_000_000;
        for (Move m : ordered(pos, legal)) {
            Position next = pos.copy();
            next.apply(m);
            int score = -search(next, 2, -1_000_000, -alpha, 1);
            if (score > bestScore) {
                bestScore = score;
                best = m;
            }
            if (score > alpha) alpha = score;
        }
        Map<String, Object> move = new LinkedHashMap<>();
        move.put("from", squareName(best.from));
        move.put("to", squareName(best.to));
        if (best.promotion != 0) move.put("promotion", String.valueOf(best.promotion));
        return move;
    }

    /** Negamax alpha-beta; score from side-to-move perspective. */
    private int search(Position pos, int depth, int alpha, int beta, int ply) {
        List<Move> legal = pos.legalMoves();
        if (legal.isEmpty()) {
            return pos.inCheck(pos.whiteToMove) ? -100_000 + ply : 0; // mate / stalemate
        }
        if (pos.halfmove >= 100 || insufficientMaterial(pos)) return 0;
        if (depth == 0) return evaluate(pos);
        int best = Integer.MIN_VALUE;
        for (Move m : ordered(pos, legal)) {
            Position next = pos.copy();
            next.apply(m);
            int score = -search(next, depth - 1, -beta, -alpha, ply + 1);
            if (score > best) best = score;
            if (best > alpha) alpha = best;
            if (alpha >= beta) break;
        }
        return best;
    }

    /** Captures first (MVV-LVA) for better pruning. */
    private List<Move> ordered(Position pos, List<Move> moves) {
        moves.sort((a, b) -> Integer.compare(moveOrderScore(pos, b), moveOrderScore(pos, a)));
        return moves;
    }

    private int moveOrderScore(Position pos, Move m) {
        char victim = pos.capturedBy(m);
        int score = victim == 0 ? 0 : 10 * value(Character.toLowerCase(victim))
                - value(Character.toLowerCase(pos.board[m.from])) / 10;
        if (m.promotion != 0) score += value(m.promotion);
        return score;
    }

    static int value(char type) {
        return switch (type) {
            case 'p' -> 100;
            case 'n' -> 320;
            case 'b' -> 330;
            case 'r' -> 500;
            case 'q' -> 900;
            case 'k' -> 20_000;
            default -> 0;
        };
    }

    // Piece-square tables (from White's perspective, a1 first). Simplified
    // versions of the classic Tomasz Michniewski tables.
    private static final int[] PST_PAWN = {
            0, 0, 0, 0, 0, 0, 0, 0,
            5, 10, 10, -20, -20, 10, 10, 5,
            5, -5, -10, 0, 0, -10, -5, 5,
            0, 0, 0, 20, 20, 0, 0, 0,
            5, 5, 10, 25, 25, 10, 5, 5,
            10, 10, 20, 30, 30, 20, 10, 10,
            50, 50, 50, 50, 50, 50, 50, 50,
            0, 0, 0, 0, 0, 0, 0, 0};
    private static final int[] PST_KNIGHT = {
            -50, -40, -30, -30, -30, -30, -40, -50,
            -40, -20, 0, 5, 5, 0, -20, -40,
            -30, 5, 10, 15, 15, 10, 5, -30,
            -30, 0, 15, 20, 20, 15, 0, -30,
            -30, 5, 15, 20, 20, 15, 5, -30,
            -30, 0, 10, 15, 15, 10, 0, -30,
            -40, -20, 0, 0, 0, 0, -20, -40,
            -50, -40, -30, -30, -30, -30, -40, -50};
    private static final int[] PST_BISHOP = {
            -20, -10, -10, -10, -10, -10, -10, -20,
            -10, 5, 0, 0, 0, 0, 5, -10,
            -10, 10, 10, 10, 10, 10, 10, -10,
            -10, 0, 10, 10, 10, 10, 0, -10,
            -10, 5, 5, 10, 10, 5, 5, -10,
            -10, 0, 5, 10, 10, 5, 0, -10,
            -10, 0, 0, 0, 0, 0, 0, -10,
            -20, -10, -10, -10, -10, -10, -10, -20};
    private static final int[] PST_ROOK = {
            0, 0, 5, 10, 10, 5, 0, 0,
            -5, 0, 0, 0, 0, 0, 0, -5,
            -5, 0, 0, 0, 0, 0, 0, -5,
            -5, 0, 0, 0, 0, 0, 0, -5,
            -5, 0, 0, 0, 0, 0, 0, -5,
            -5, 0, 0, 0, 0, 0, 0, -5,
            5, 10, 10, 10, 10, 10, 10, 5,
            0, 0, 5, 10, 10, 5, 0, 0};
    private static final int[] PST_QUEEN = {
            -20, -10, -10, -5, -5, -10, -10, -20,
            -10, 0, 5, 0, 0, 5, 0, -10,
            -10, 5, 5, 5, 5, 5, 5, -10,
            -5, 0, 5, 5, 5, 5, 0, -5,
            0, 0, 5, 5, 5, 5, 0, -5,
            -10, 0, 5, 5, 5, 5, 0, -10,
            -10, 0, 0, 0, 0, 0, 0, -10,
            -20, -10, -10, -5, -5, -10, -10, -20};
    private static final int[] PST_KING = {
            20, 30, 10, 0, 0, 10, 30, 20,
            20, 20, 0, 0, 0, 0, 20, 20,
            -10, -20, -20, -20, -20, -20, -20, -10,
            -20, -30, -30, -40, -40, -30, -30, -20,
            -30, -40, -40, -50, -50, -40, -40, -30,
            -30, -40, -40, -50, -50, -40, -40, -30,
            -30, -40, -40, -50, -50, -40, -40, -30,
            -30, -40, -40, -50, -50, -40, -40, -30};

    private int evaluate(Position pos) {
        int score = 0;
        for (int sq = 0; sq < 64; sq++) {
            char c = pos.board[sq];
            if (c == 0) continue;
            boolean white = Character.isUpperCase(c);
            char type = Character.toLowerCase(c);
            int pstSq = white ? sq : (7 - rank(sq)) * 8 + file(sq);
            int[] table = switch (type) {
                case 'p' -> PST_PAWN;
                case 'n' -> PST_KNIGHT;
                case 'b' -> PST_BISHOP;
                case 'r' -> PST_ROOK;
                case 'q' -> PST_QUEEN;
                default -> PST_KING;
            };
            int v = value(type) + table[pstSq];
            score += white ? v : -v;
        }
        return pos.whiteToMove ? score : -score;
    }

    // ------------------------------------------------------------- helpers
    static int file(int sq) { return sq % 8; }
    static int rank(int sq) { return sq / 8; } // 0 = rank 1 (White home)
    static int square(int file, int rank) { return rank * 8 + file; }
    static boolean onBoard(int file, int rank) {
        return file >= 0 && file < 8 && rank >= 0 && rank < 8;
    }
    static String squareName(int sq) {
        return "" + (char) ('a' + file(sq)) + (char) ('1' + rank(sq));
    }
    static int parseSquare(String name) {
        return square(name.charAt(0) - 'a', name.charAt(1) - '1');
    }

    record Move(int from, int to, char promotion) {
        String uci() {
            return squareName(from) + squareName(to) + (promotion == 0 ? "" : promotion);
        }
    }

    /** Mutable position; board[0]=a1 … board[63]=h8, uppercase = White. */
    static final class Position {
        final char[] board = new char[64];
        boolean whiteToMove = true;
        int castling; // 1=K 2=Q 4=k 8=q
        int ep = -1;  // en-passant target square or -1
        int halfmove;
        int fullmove = 1;

        Position copy() {
            Position p = new Position();
            System.arraycopy(board, 0, p.board, 0, 64);
            p.whiteToMove = whiteToMove;
            p.castling = castling;
            p.ep = ep;
            p.halfmove = halfmove;
            p.fullmove = fullmove;
            return p;
        }

        static Position fromFen(String fen) {
            Position p = new Position();
            String[] parts = fen.trim().split("\\s+");
            String[] rows = parts[0].split("/");
            for (int r = 0; r < 8; r++) {
                int f = 0;
                for (char c : rows[r].toCharArray()) {
                    if (Character.isDigit(c)) {
                        f += c - '0';
                    } else {
                        p.board[square(f, 7 - r)] = c;
                        f++;
                    }
                }
            }
            p.whiteToMove = parts.length < 2 || parts[1].equals("w");
            if (parts.length > 2) {
                if (parts[2].contains("K")) p.castling |= 1;
                if (parts[2].contains("Q")) p.castling |= 2;
                if (parts[2].contains("k")) p.castling |= 4;
                if (parts[2].contains("q")) p.castling |= 8;
            }
            p.ep = parts.length > 3 && !parts[3].equals("-") ? parseSquare(parts[3]) : -1;
            p.halfmove = parts.length > 4 ? Integer.parseInt(parts[4]) : 0;
            p.fullmove = parts.length > 5 ? Integer.parseInt(parts[5]) : 1;
            return p;
        }

        String toFen() {
            StringBuilder sb = new StringBuilder();
            for (int r = 7; r >= 0; r--) {
                int empty = 0;
                for (int f = 0; f < 8; f++) {
                    char c = board[square(f, r)];
                    if (c == 0) {
                        empty++;
                    } else {
                        if (empty > 0) { sb.append(empty); empty = 0; }
                        sb.append(c);
                    }
                }
                if (empty > 0) sb.append(empty);
                if (r > 0) sb.append('/');
            }
            sb.append(whiteToMove ? " w " : " b ");
            String rights = ((castling & 1) != 0 ? "K" : "") + ((castling & 2) != 0 ? "Q" : "")
                    + ((castling & 4) != 0 ? "k" : "") + ((castling & 8) != 0 ? "q" : "");
            sb.append(rights.isEmpty() ? "-" : rights);
            sb.append(' ').append(ep < 0 ? "-" : squareName(ep));
            sb.append(' ').append(halfmove).append(' ').append(fullmove);
            return sb.toString();
        }

        /** Repetition key: placement + side + castling + ep. */
        String key() {
            String fen = toFen();
            return fen.substring(0, fen.lastIndexOf(' ', fen.lastIndexOf(' ') - 1));
        }

        int kingSquare(boolean white) {
            char king = white ? 'K' : 'k';
            for (int sq = 0; sq < 64; sq++) if (board[sq] == king) return sq;
            return -1;
        }

        boolean inCheck(boolean white) {
            int king = kingSquare(white);
            return king >= 0 && attacked(king, !white);
        }

        boolean attacked(int sq, boolean byWhite) {
            int f = file(sq), r = rank(sq);
            // pawns
            int pawnRank = byWhite ? r - 1 : r + 1;
            char pawn = byWhite ? 'P' : 'p';
            for (int df : new int[]{-1, 1}) {
                if (onBoard(f + df, pawnRank) && board[square(f + df, pawnRank)] == pawn) return true;
            }
            // knights
            char knight = byWhite ? 'N' : 'n';
            for (int[] d : KNIGHT_DIRS) {
                if (onBoard(f + d[0], r + d[1]) && board[square(f + d[0], r + d[1])] == knight) return true;
            }
            // king
            char king = byWhite ? 'K' : 'k';
            for (int df = -1; df <= 1; df++) {
                for (int dr = -1; dr <= 1; dr++) {
                    if ((df != 0 || dr != 0) && onBoard(f + df, r + dr)
                            && board[square(f + df, r + dr)] == king) return true;
                }
            }
            // sliders
            for (int[] d : ROOK_DIRS) if (sliderAttacks(f, r, d, byWhite, 'r')) return true;
            for (int[] d : BISHOP_DIRS) if (sliderAttacks(f, r, d, byWhite, 'b')) return true;
            return false;
        }

        private boolean sliderAttacks(int f, int r, int[] d, boolean byWhite, char slider) {
            int nf = f + d[0], nr = r + d[1];
            while (onBoard(nf, nr)) {
                char c = board[square(nf, nr)];
                if (c != 0) {
                    return Character.isUpperCase(c) == byWhite
                            && (Character.toLowerCase(c) == slider || Character.toLowerCase(c) == 'q');
                }
                nf += d[0];
                nr += d[1];
            }
            return false;
        }

        char capturedBy(Move m) {
            char target = board[m.to];
            if (target != 0) return target;
            // en passant: pawn moves diagonally onto the empty ep square
            if (Character.toLowerCase(board[m.from]) == 'p' && m.to == ep
                    && file(m.from) != file(m.to)) {
                return board[square(file(m.to), rank(m.from))];
            }
            return 0;
        }

        List<Move> legalMoves() {
            List<Move> legal = new ArrayList<>();
            for (Move m : pseudoMoves()) {
                Position next = copy();
                next.apply(m);
                if (!next.inCheck(whiteToMove)) legal.add(m);
            }
            return legal;
        }

        private List<Move> pseudoMoves() {
            List<Move> moves = new ArrayList<>();
            for (int sq = 0; sq < 64; sq++) {
                char c = board[sq];
                if (c == 0 || Character.isUpperCase(c) != whiteToMove) continue;
                int f = file(sq), r = rank(sq);
                switch (Character.toLowerCase(c)) {
                    case 'p' -> pawnMoves(moves, sq, f, r);
                    case 'n' -> stepMoves(moves, sq, f, r, KNIGHT_DIRS);
                    case 'k' -> {
                        stepMoves(moves, sq, f, r, KING_DIRS);
                        castlingMoves(moves, sq);
                    }
                    case 'b' -> slideMoves(moves, sq, f, r, BISHOP_DIRS);
                    case 'r' -> slideMoves(moves, sq, f, r, ROOK_DIRS);
                    case 'q' -> {
                        slideMoves(moves, sq, f, r, BISHOP_DIRS);
                        slideMoves(moves, sq, f, r, ROOK_DIRS);
                    }
                    default -> { }
                }
            }
            return moves;
        }

        private boolean ownPiece(int sq) {
            return board[sq] != 0 && Character.isUpperCase(board[sq]) == whiteToMove;
        }

        private void pawnMoves(List<Move> moves, int sq, int f, int r) {
            int dir = whiteToMove ? 1 : -1;
            int startRank = whiteToMove ? 1 : 6;
            int promoRank = whiteToMove ? 7 : 0;
            int oneR = r + dir;
            if (onBoard(f, oneR) && board[square(f, oneR)] == 0) {
                addPawnMove(moves, sq, square(f, oneR), promoRank);
                int twoR = r + 2 * dir;
                if (r == startRank && board[square(f, twoR)] == 0) {
                    moves.add(new Move(sq, square(f, twoR), (char) 0));
                }
            }
            for (int df : new int[]{-1, 1}) {
                int nf = f + df;
                if (!onBoard(nf, oneR)) continue;
                int target = square(nf, oneR);
                boolean enemy = board[target] != 0 && !ownPiece(target);
                if (enemy || target == ep) addPawnMove(moves, sq, target, promoRank);
            }
        }

        private void addPawnMove(List<Move> moves, int from, int to, int promoRank) {
            if (rank(to) == promoRank) {
                for (char p : new char[]{'q', 'r', 'b', 'n'}) moves.add(new Move(from, to, p));
            } else {
                moves.add(new Move(from, to, (char) 0));
            }
        }

        private void stepMoves(List<Move> moves, int sq, int f, int r, int[][] dirs) {
            for (int[] d : dirs) {
                int nf = f + d[0], nr = r + d[1];
                if (onBoard(nf, nr) && !ownPiece(square(nf, nr))) {
                    moves.add(new Move(sq, square(nf, nr), (char) 0));
                }
            }
        }

        private void slideMoves(List<Move> moves, int sq, int f, int r, int[][] dirs) {
            for (int[] d : dirs) {
                int nf = f + d[0], nr = r + d[1];
                while (onBoard(nf, nr)) {
                    int target = square(nf, nr);
                    if (ownPiece(target)) break;
                    moves.add(new Move(sq, target, (char) 0));
                    if (board[target] != 0) break;
                    nf += d[0];
                    nr += d[1];
                }
            }
        }

        private void castlingMoves(List<Move> moves, int kingSq) {
            int home = whiteToMove ? 0 : 7;
            if (kingSq != square(4, home) || inCheck(whiteToMove)) return;
            int kingSide = whiteToMove ? 1 : 4;
            int queenSide = whiteToMove ? 2 : 8;
            char rook = whiteToMove ? 'R' : 'r';
            if ((castling & kingSide) != 0
                    && board[square(7, home)] == rook
                    && board[square(5, home)] == 0 && board[square(6, home)] == 0
                    && !attacked(square(5, home), !whiteToMove)
                    && !attacked(square(6, home), !whiteToMove)) {
                moves.add(new Move(kingSq, square(6, home), (char) 0));
            }
            if ((castling & queenSide) != 0
                    && board[square(0, home)] == rook
                    && board[square(3, home)] == 0 && board[square(2, home)] == 0
                    && board[square(1, home)] == 0
                    && !attacked(square(3, home), !whiteToMove)
                    && !attacked(square(2, home), !whiteToMove)) {
                moves.add(new Move(kingSq, square(2, home), (char) 0));
            }
        }

        /** Apply a (pseudo-)legal move, updating all position state. */
        void apply(Move m) {
            char piece = board[m.from];
            char type = Character.toLowerCase(piece);
            boolean capture = capturedBy(m) != 0;

            if (type == 'p' && m.to == ep && board[m.to] == 0 && file(m.from) != file(m.to)) {
                board[square(file(m.to), rank(m.from))] = 0; // en-passant victim
            }
            board[m.to] = m.promotion != 0
                    ? (whiteToMove ? Character.toUpperCase(m.promotion) : m.promotion)
                    : piece;
            board[m.from] = 0;

            if (type == 'k' && Math.abs(file(m.to) - file(m.from)) == 2) {
                int home = rank(m.from);
                if (file(m.to) == 6) { // O-O
                    board[square(5, home)] = board[square(7, home)];
                    board[square(7, home)] = 0;
                } else { // O-O-O
                    board[square(3, home)] = board[square(0, home)];
                    board[square(0, home)] = 0;
                }
            }

            // castling rights
            if (piece == 'K') castling &= ~3;
            if (piece == 'k') castling &= ~12;
            if (m.from == square(7, 0) || m.to == square(7, 0)) castling &= ~1;
            if (m.from == square(0, 0) || m.to == square(0, 0)) castling &= ~2;
            if (m.from == square(7, 7) || m.to == square(7, 7)) castling &= ~4;
            if (m.from == square(0, 7) || m.to == square(0, 7)) castling &= ~8;

            ep = type == 'p' && Math.abs(rank(m.to) - rank(m.from)) == 2
                    ? square(file(m.from), (rank(m.from) + rank(m.to)) / 2) : -1;
            halfmove = (type == 'p' || capture) ? 0 : halfmove + 1;
            if (!whiteToMove) fullmove++;
            whiteToMove = !whiteToMove;
        }

        private static final int[][] KNIGHT_DIRS =
                {{1, 2}, {2, 1}, {2, -1}, {1, -2}, {-1, -2}, {-2, -1}, {-2, 1}, {-1, 2}};
        private static final int[][] KING_DIRS =
                {{1, 0}, {1, 1}, {0, 1}, {-1, 1}, {-1, 0}, {-1, -1}, {0, -1}, {1, -1}};
        private static final int[][] ROOK_DIRS = {{1, 0}, {-1, 0}, {0, 1}, {0, -1}};
        private static final int[][] BISHOP_DIRS = {{1, 1}, {1, -1}, {-1, 1}, {-1, -1}};
    }
}
