package com.boardverse.service;

import com.boardverse.domain.User;
import com.boardverse.repo.UserRepository;
import com.fasterxml.jackson.databind.ObjectMapper;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.security.crypto.bcrypt.BCryptPasswordEncoder;
import org.springframework.stereotype.Service;

import javax.crypto.Mac;
import javax.crypto.spec.SecretKeySpec;
import java.nio.charset.StandardCharsets;
import java.time.Instant;
import java.util.Base64;
import java.util.Map;
import java.util.Optional;

/**
 * Registration/login with BCrypt password hashing and a compact HMAC-SHA256
 * JWT (header.payload.signature, 30-day expiry). Hand-rolled to keep the
 * dependency list tiny; swap for spring-security + a JWT library if you grow.
 * Secret comes from BOARDVERSE_JWT_SECRET (dev default in application.properties).
 */
@Service
public class AuthService {

    private final UserRepository users;
    private final BCryptPasswordEncoder encoder = new BCryptPasswordEncoder();
    private final ObjectMapper json = new ObjectMapper();
    private final byte[] secret;

    public AuthService(UserRepository users,
                       @Value("${boardverse.jwt-secret}") String secret) {
        this.users = users;
        this.secret = secret.getBytes(StandardCharsets.UTF_8);
    }

    public User register(String username, String password, String displayName) {
        String clean = username == null ? "" : username.trim().toLowerCase();
        if (!clean.matches("[a-z0-9_]{3,40}")) {
            throw new IllegalArgumentException("Username must be 3-40 chars: letters, numbers, underscore");
        }
        if (password == null || password.length() < 6) {
            throw new IllegalArgumentException("Password must be at least 6 characters");
        }
        if (users.findByUsername(clean).isPresent()) {
            throw new IllegalArgumentException("Username already taken");
        }
        String name = (displayName == null || displayName.isBlank()) ? clean : displayName.trim();
        return users.save(new User(clean, encoder.encode(password), name));
    }

    public User login(String username, String password) {
        User user = users.findByUsername(username == null ? "" : username.trim().toLowerCase())
                .orElseThrow(() -> new IllegalArgumentException("Invalid username or password"));
        if (!encoder.matches(password == null ? "" : password, user.getPasswordHash())) {
            throw new IllegalArgumentException("Invalid username or password");
        }
        return user;
    }

    public String issueToken(User user) {
        try {
            String header = b64(json.writeValueAsBytes(Map.of("alg", "HS256", "typ", "JWT")));
            long exp = Instant.now().getEpochSecond() + 30L * 24 * 3600;
            String payload = b64(json.writeValueAsBytes(Map.of(
                    "sub", String.valueOf(user.getId()),
                    "username", user.getUsername(),
                    "exp", exp)));
            String unsigned = header + "." + payload;
            return unsigned + "." + b64(sign(unsigned));
        } catch (Exception e) {
            throw new IllegalStateException("Could not issue token", e);
        }
    }

    /** Returns the authenticated user for a Bearer token, or empty if invalid/expired. */
    public Optional<User> authenticate(String token) {
        try {
            if (token == null) return Optional.empty();
            String[] parts = token.split("\\.");
            if (parts.length != 3) return Optional.empty();
            String expected = b64(sign(parts[0] + "." + parts[1]));
            if (!constantTimeEquals(expected, parts[2])) return Optional.empty();
            @SuppressWarnings("unchecked")
            Map<String, Object> payload = json.readValue(
                    Base64.getUrlDecoder().decode(parts[1]), Map.class);
            long exp = ((Number) payload.get("exp")).longValue();
            if (exp < Instant.now().getEpochSecond()) return Optional.empty();
            return users.findById(Long.parseLong((String) payload.get("sub")));
        } catch (Exception e) {
            return Optional.empty();
        }
    }

    public User requireUser(String authorizationHeader) {
        String token = authorizationHeader != null && authorizationHeader.startsWith("Bearer ")
                ? authorizationHeader.substring(7) : null;
        return authenticate(token)
                .orElseThrow(() -> new UnauthorizedException("Login required"));
    }

    private byte[] sign(String data) throws Exception {
        Mac mac = Mac.getInstance("HmacSHA256");
        mac.init(new SecretKeySpec(secret, "HmacSHA256"));
        return mac.doFinal(data.getBytes(StandardCharsets.UTF_8));
    }

    private static String b64(byte[] bytes) {
        return Base64.getUrlEncoder().withoutPadding().encodeToString(bytes);
    }

    private static boolean constantTimeEquals(String a, String b) {
        if (a.length() != b.length()) return false;
        int diff = 0;
        for (int i = 0; i < a.length(); i++) diff |= a.charAt(i) ^ b.charAt(i);
        return diff == 0;
    }

    public static class UnauthorizedException extends RuntimeException {
        public UnauthorizedException(String message) { super(message); }
    }
}
