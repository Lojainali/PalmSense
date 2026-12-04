import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../core/routes/app_routes.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/app_bottom_nav_bar.dart';
import '../../core/widgets/custom_dropdown_field.dart';
import '../../logic/auth/auth_cubit.dart';
import '../../logic/language/language_cubit.dart';
import '../../logic/main_nav/main_nav_cubit.dart';
import '../dashboard/dashboard_screen.dart';
import '../library/library_screen.dart';
import '../profile/profile_screen.dart';

import '../../logic/scan/scan_cubit.dart';

class MainShell extends StatelessWidget {
  const MainShell({super.key});

  void _showScanSourcePicker(BuildContext context) {
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetContext) => ScanSourceSheet(
        onCamera: () {
          Navigator.of(sheetContext).pop();
          context.read<ScanCubit>().captureDirect(context);
        },
        onGallery: () {
          Navigator.of(sheetContext).pop();
          context.read<ScanCubit>().pickFromGalleryDirect(context);
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<MainNavCubit, int>(
      builder: (context, index) {
        return Scaffold(
          body: IndexedStack(
            index: index,
            children: const [
              DashboardScreen(),
              LibraryScreen(),
              ProfileScreen(),
            ],
          ),
          bottomNavigationBar: AppBottomNavBar(
            currentIndex: index,
            onTabSelected: (i) => context.read<MainNavCubit>().setIndex(i),
            onScanTap: () => _showScanSourcePicker(context),
            onAssistantTap: () =>
                Navigator.of(context).pushNamed(AppRoutes.assistant),
          ),
        );
      },
    );
  }
}

/// The sheet the Scan button opens: the palm's block, when the farm has more
/// than one, then Camera or Gallery.
class ScanSourceSheet extends StatefulWidget {
  final VoidCallback onCamera;
  final VoidCallback onGallery;

  const ScanSourceSheet(
      {super.key, required this.onCamera, required this.onGallery});

  @override
  State<ScanSourceSheet> createState() => _ScanSourceSheetState();
}

class _ScanSourceSheetState extends State<ScanSourceSheet> {
  late final List<String> _blocks;

  @override
  void initState() {
    super.initState();
    _blocks =
        context.read<AuthCubit>().state.user?.blockLabels ?? const ['Block A'];
    // The last block chosen stays selected, so the palms of one block need
    // no change between scans.
    final scan = context.read<ScanCubit>();
    if (!_blocks.contains(scan.blockLabel)) scan.blockLabel = _blocks.first;
  }

  @override
  Widget build(BuildContext context) {
    final lang = context.read<LanguageCubit>().state;
    final isAr = lang.contains('ar') || lang.contains('العربية');
    final scan = context.read<ScanCubit>();

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 36,
              height: 4,
              margin: const EdgeInsets.only(bottom: 20),
              decoration: BoxDecoration(
                color: Colors.grey.shade300,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            Text(
              isAr ? 'اختر مصدر الصورة' : 'Choose Image Source',
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
            if (_blocks.length > 1) ...[
              const SizedBox(height: 20),
              CustomDropdownField(
                key: const Key('scan-block'),
                label: isAr ? 'كتلة النخلة' : "Palm's block",
                hint: isAr ? 'اختر الكتلة' : 'Choose the block',
                value: scan.blockLabel,
                items: _blocks,
                onChanged: (block) {
                  if (block != null) scan.blockLabel = block;
                },
              ),
            ],
            const SizedBox(height: 20),
            Row(
              children: [
                Expanded(
                  child: _SourceOption(
                    icon: Icons.camera_alt_rounded,
                    label: isAr ? 'الكاميرا' : 'Camera',
                    onTap: widget.onCamera,
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: _SourceOption(
                    icon: Icons.photo_library_rounded,
                    label: isAr ? 'المعرض' : 'Gallery',
                    onTap: widget.onGallery,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }
}

class _SourceOption extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const _SourceOption({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 20),
        decoration: BoxDecoration(
          color: AppColors.primary.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: AppColors.primary.withValues(alpha: 0.2)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 36, color: AppColors.primary),
            const SizedBox(height: 8),
            Text(label,
                style: const TextStyle(
                    fontWeight: FontWeight.w600, color: AppColors.primary)),
          ],
        ),
      ),
    );
  }
}
