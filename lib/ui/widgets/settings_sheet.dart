import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/app_info.dart';
import '../../core/format.dart';
import '../../core/jalali.dart';
import '../../core/theme.dart';
import '../../main.dart';
import '../../state/app_state.dart';
import 'glass.dart';
import 'subjects_manager.dart';

Future<void> openSettings(BuildContext context) {
  return showAppSheet<void>(context, const SettingsSheet());
}

class SettingsSheet extends StatefulWidget {
  const SettingsSheet({super.key});

  @override
  State<SettingsSheet> createState() => _SettingsSheetState();
}

class _SettingsSheetState extends State<SettingsSheet> {
  late final AppState _state = AppScope.of(context, listen: false);
  late final TextEditingController _name =
      TextEditingController(text: _state.name);
  late double _goal;
  Timer? _nameDebounce;
  bool _nameDirty = false;

  @override
  void initState() {
    super.initState();
    // Clamp the saved goal into the slider range (30..360) so an old or
    // hand-edited value can never push the slider out of bounds.
    _goal = _state.dailyGoalMinutes.toDouble().clamp(30, 360);
  }

  /// Saves the name now (used on submit and when the sheet closes).
  void _saveNameNow() {
    _nameDebounce?.cancel();
    if (!_nameDirty) return;
    _nameDirty = false;
    _state.setName(_name.text);
  }

  /// Debounced save while typing: a disk write on every keystroke used to
  /// rebuild the whole app; now it waits 500ms after the last keystroke.
  void _onNameChanged(String _) {
    _nameDirty = true;
    _nameDebounce?.cancel();
    _nameDebounce = Timer(const Duration(milliseconds: 500), _saveNameNow);
  }

  @override
  void dispose() {
    _saveNameNow();
    _nameDebounce?.cancel();
    _name.dispose();
    super.dispose();
  }

  Future<void> _confirmReset() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('پاک کردن همهٔ دادهٔ‌ها؟'),
        content: const Text(
          'همهٔ کارها، درس‌ها و جلسه‌های تمرکز حذف می‌شوند. این کار قابل بازگشت نیست.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('انصراف'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text('پاک کن', style: TextStyle(color: ctx.colors.coral)),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      _state.clearAllData();
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final subjects = AppScope.of(context).subjects;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [c.primary, c.pink],
                  ),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: const Icon(Icons.tune_rounded,
                    color: Colors.white, size: 22),
              ),
              const SizedBox(width: 12),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('تنظیمات',
                      style: Theme.of(context).textTheme.headlineSmall),
                  Text('زمان‌یار را برای خودت تنظیم کن',
                      style: Theme.of(context).textTheme.bodySmall),
                ],
              ),
            ],
          ),
          const SizedBox(height: 22),
          _Label('نام تو'),
          const SizedBox(height: 8),
          TextField(
            controller: _name,
            decoration: InputDecoration(
              hintText: 'مثلاً: سارا',
              prefixIcon: Icon(Icons.person_rounded, size: 20, color: c.muted),
            ),
            onChanged: _onNameChanged,
            onSubmitted: (_) => _saveNameNow(),
          ),
          const SizedBox(height: 22),
          _Label('ظاهر'),
          const SizedBox(height: 8),
          Row(
            children: [
              _ThemeChoice(
                label: 'تیره',
                icon: Icons.dark_mode_rounded,
                selected: _state.themeMode == ThemeMode.dark,
                onTap: () =>
                    setState(() => _state.setThemeMode(ThemeMode.dark)),
              ),
              const SizedBox(width: 8),
              _ThemeChoice(
                label: 'روشن',
                icon: Icons.light_mode_rounded,
                selected: _state.themeMode == ThemeMode.light,
                onTap: () =>
                    setState(() => _state.setThemeMode(ThemeMode.light)),
              ),
              const SizedBox(width: 8),
              _ThemeChoice(
                label: 'سیستم',
                icon: Icons.auto_mode_rounded,
                selected: _state.themeMode == ThemeMode.system,
                onTap: () =>
                    setState(() => _state.setThemeMode(ThemeMode.system)),
              ),
            ],
          ),
          const SizedBox(height: 22),
          _Label('درس‌ها'),
          const SizedBox(height: 8),
          GlassCard(
            padding: const EdgeInsets.all(14),
            radius: 18,
            onTap: () => openSubjectsManager(context),
            child: Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: c.primary.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(13),
                  ),
                  child: Icon(Icons.menu_book_rounded,
                      color: c.primarySoft, size: 21),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('مدیریت درس‌ها',
                          style: Theme.of(context).textTheme.titleSmall),
                      const SizedBox(height: 3),
                      Text(
                        subjects.isEmpty
                            ? 'هنوز درسی اضافه نکرده‌ای'
                            : '${faDigits(subjects.length)} درس ثبت شده',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                Icon(Icons.chevron_left_rounded, color: c.muted, size: 20),
              ],
            ),
          ),
          const SizedBox(height: 22),
          Row(
            children: [
              _Label('هدف تمرکز روزانه'),
              const Spacer(),
              Pill(
                label: prettyMinutes(_goal.round()),
                color: c.primarySoft,
              ),
            ],
          ),
          const SizedBox(height: 4),
          SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 6,
              activeTrackColor: c.primary,
              inactiveTrackColor: c.surfaceAlt,
              thumbColor: Colors.white,
              overlayColor: c.primary.withValues(alpha: 0.16),
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 9),
            ),
            child: Slider(
              value: _goal.clamp(30, 360),
              min: 30,
              max: 360,
              divisions: 22,
              onChanged: (v) => setState(() => _goal = v),
              onChangeEnd: (v) => _state.setDailyGoal(v.round()),
            ),
          ),
          const SizedBox(height: 10),
          _Label('مدت استراحت'),
          const SizedBox(height: 8),
          Row(
            children: [
              for (final m in [5, 10, 15]) ...[
                Expanded(
                  child: _BreakChoice(
                    label: '${faDigits(m)} دقیقه',
                    selected: _state.breakMinutes == m,
                    onTap: () {
                      setState(() => _state.setBreakMinutes(m));
                      TimerScope.of(context, listen: false)
                          .setBreakMinutes(m);
                    },
                  ),
                ),
                if (m != 15) const SizedBox(width: 8),
              ],
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'بعد از هر ۴ جلسهٔ تمرکز، یک استراحت طولانی ۱۵ دقیقه‌ای داری.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 22),
          _Label('پشتیبان‌گیری'),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => _exportJson(context),
                  icon: const Icon(Icons.ios_share_rounded, size: 18),
                  label: const Text('کپی JSON پشتیبان'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => _importJsonDialog(context),
                  icon: const Icon(Icons.file_download_outlined, size: 18),
                  label: const Text('وارد کردن JSON'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'همهٔ داده‌ها (کارها، درس‌ها، جلسه‌ها و تنظیمات) در یک متن JSON کپی می‌شود؛ برای بازگردانی همان متن را اینجا بچسبان.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 22),
          _Label('دربارهٔ برنامه'),
          const SizedBox(height: 8),
          GlassCard(
            padding: const EdgeInsets.all(16),
            radius: 20,
            child: Column(
              children: [
                Row(
                  children: [
                    Container(
                      width: 46,
                      height: 46,
                      decoration: BoxDecoration(
                        gradient: LinearGradient(colors: [c.primary, c.mint]),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: const Icon(Icons.auto_awesome_rounded,
                          color: Colors.white, size: 22),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('زمان‌یار',
                              style: Theme.of(context).textTheme.titleMedium),
                          Text(
                            'نسخهٔ ${faDigits(appVersion)} • برنامه‌ریز درس و تمرکز',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Divider(color: c.border, height: 1),
                const SizedBox(height: 12),
                Text(
                  'همهٔ داده‌ها فقط روی همین گوشی ذخیره می‌شوند و به اینترنت نیازی نیست.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          GestureDetector(
            onTap: _confirmReset,
            child: Container(
              height: 48,
              decoration: BoxDecoration(
                color: c.coral.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: c.coral.withValues(alpha: 0.35)),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.delete_sweep_rounded, size: 18, color: c.coral),
                  const SizedBox(width: 8),
                  Text(
                    'پاک کردن همهٔ داده‌ها',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: c.coral,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _exportJson(BuildContext context) async {
    final json = _state.exportJson();
    await Clipboard.setData(ClipboardData(text: json));
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('پشتیبان JSON کپی شد')),
    );
  }

  Future<void> _importJsonDialog(BuildContext context) async {
    final controller = TextEditingController();
    final pasted = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('وارد کردن پشتیبان'),
        content: SizedBox(
          width: double.maxFinite,
          child: TextField(
            controller: controller,
            maxLines: 8,
            minLines: 5,
            decoration: const InputDecoration(
              hintText: 'متن JSON پشتیبان را اینجا بچسبان…',
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('انصراف'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, controller.text),
            child: const Text('وارد کن'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (pasted == null || pasted.trim().isEmpty) return;
    final ok = _state.tryImportJson(pasted.trim());
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          ok
              ? 'پشتیبان با موفقیت وارد شد'
              : 'JSON نامعتبر است؛ داده‌های فعلی دست نخورده باقی ماند',
        ),
      ),
    );
    if (ok) {
      setState(
        () => _goal = _state.dailyGoalMinutes.toDouble().clamp(30, 360),
      );
    }
  }
}

class _BreakChoice extends StatelessWidget {
  const _BreakChoice({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(vertical: 11),
        decoration: BoxDecoration(
          color: selected ? c.primary.withValues(alpha: 0.16) : c.surfaceAlt,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected ? c.primary.withValues(alpha: 0.6) : c.border,
          ),
        ),
        child: Center(
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              color: selected ? c.primarySoft : c.muted,
            ),
          ),
        ),
      ),
    );
  }
}

class _Label extends StatelessWidget {
  const _Label(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: Theme.of(context)
          .textTheme
          .labelLarge
          ?.copyWith(color: context.colors.muted, fontSize: 12.5),
    );
  }
}

class _ThemeChoice extends StatelessWidget {
  const _ThemeChoice({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(vertical: 13),
          decoration: BoxDecoration(
            color: selected ? c.primary.withValues(alpha: 0.16) : c.surfaceAlt,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: selected ? c.primary.withValues(alpha: 0.6) : c.border,
            ),
          ),
          child: Column(
            children: [
              Icon(icon, size: 20, color: selected ? c.primarySoft : c.muted),
              const SizedBox(height: 6),
              Text(
                label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: selected ? c.text : c.muted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
