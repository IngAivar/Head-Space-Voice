part of 'main.dart';

/// Replaces the first-launch greeting with the library on the same navigation stack.
/// (Заменяет приветствие первого запуска библиотекой в том же стеке навигации.)
class _Welcome extends StatelessWidget {
  const _Welcome();

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: paper,
    body: SafeArea(
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 360),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Image.asset(
                  'assets/welcome_cat.png',
                  height: (MediaQuery.sizeOf(context).height * .36).clamp(
                    150.0,
                    280.0,
                  ),
                  semanticLabel: 'Рыжий котёнок на книге машет лапкой',
                ),
                const SizedBox(height: 26),
                Text(
                  'Добро пожаловать!',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: 'serif',
                    fontSize: 26,
                    fontWeight: FontWeight.bold,
                    color: clay,
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  'Добавляйте книги с устройства, читайте или слушайте их. Headspace Voice запомнит, где вы остановились.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: ink, fontSize: 16, height: 1.45),
                ),
                const SizedBox(height: 30),
                FilledButton(
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(48),
                    backgroundColor: orange,
                    foregroundColor: currentTheme.onButton,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  onPressed: () => Navigator.pushReplacement<void, void>(
                    context,
                    MaterialPageRoute(builder: (_) => const Library()),
                  ),
                  child: const Text('Перейти в библиотеку'),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
