import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../app_state.dart';
import '../theme.dart';

class AuthScreen extends StatefulWidget {
  const AuthScreen({super.key});
  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  bool registerMode = false;
  bool busy = false;
  String? error;
  final username = TextEditingController();
  final password = TextEditingController();
  final displayName = TextEditingController();

  Future<void> submit() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final state = context.read<AppState>();
      if (registerMode) {
        await state.register(
            username.text.trim(), password.text, displayName.text.trim());
      } else {
        await state.login(username.text.trim(), password.text);
      }
    } catch (e) {
      setState(() => error = '$e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text('🎲',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 64)),
                Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  for (final (i, ch) in 'BOARDVERSE'.split('').indexed)
                    Text(ch,
                        style: TextStyle(
                            fontSize: 34,
                            fontWeight: FontWeight.w900,
                            color: context.pal.fg(candy[i % candy.length]))),
                ]),
                const SizedBox(height: 8),
                const Text('♟️ 🎯 🃏 🎤',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 22)),
                const SizedBox(height: 28),
                Padding(
                  padding: const EdgeInsets.all(4),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SegmentedButton<bool>(
                        segments: const [
                          ButtonSegment(value: false, label: Text('👋 Login')),
                          ButtonSegment(value: true, label: Text('✨ Join')),
                        ],
                        selected: {registerMode},
                        onSelectionChanged: (s) =>
                            setState(() => registerMode = s.first),
                      ),
                      const SizedBox(height: 16),
                      TextField(
                        controller: username,
                        decoration:
                            const InputDecoration(labelText: 'Username'),
                        autocorrect: false,
                      ),
                      if (registerMode) ...[
                        const SizedBox(height: 12),
                        TextField(
                          controller: displayName,
                          decoration:
                              const InputDecoration(labelText: 'Display name'),
                        ),
                      ],
                      const SizedBox(height: 12),
                      TextField(
                        controller: password,
                        obscureText: true,
                        decoration:
                            const InputDecoration(labelText: 'Password'),
                        onSubmitted: (_) => submit(),
                      ),
                      if (error != null) ...[
                        const SizedBox(height: 10),
                        Text(error!,
                            style: TextStyle(color: context.pal.fg(danger))),
                      ],
                      const SizedBox(height: 16),
                      FilledButton(
                        onPressed: busy ? null : submit,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: Text(busy
                              ? '…'
                              : registerMode
                                  ? 'Let\'s go 🚀'
                                  : 'Play ▶'),
                        ),
                      ),
                      const SizedBox(height: 10),
                      Text('aman / demo1234',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                              color: context.pal.muted, fontSize: 13)),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
