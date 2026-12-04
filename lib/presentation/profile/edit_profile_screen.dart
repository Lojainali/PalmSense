import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:image_picker/image_picker.dart';
import '../../core/routes/app_routes.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/custom_text_field.dart';
import '../../core/widgets/primary_button.dart';
import '../../data/mock/mock_data.dart';
import '../../logic/auth/auth_cubit.dart';
import '../../logic/language/language_cubit.dart';

class EditProfileScreen extends StatefulWidget {
  /// Picks an image and returns its path; tests replace the gallery picker.
  final Future<String?> Function()? pickImagePath;

  const EditProfileScreen({super.key, this.pickImagePath});

  @override
  State<EditProfileScreen> createState() => _EditProfileScreenState();
}

class _EditProfileScreenState extends State<EditProfileScreen> {
  late final TextEditingController _nameController;
  late final TextEditingController _emailController;
  final ImagePicker _picker = ImagePicker();
  File? _avatarFile;

  /// Picked but not saved yet; only Save Changes keeps it.
  File? _pendingAvatar;
  bool _saving = false;
  bool _deleting = false;

  @override
  void initState() {
    super.initState();
    final user = context.read<AuthCubit>().state.user ?? MockData.currentUser;
    _nameController = TextEditingController(text: user.fullName);
    _emailController = TextEditingController(text: user.email);
    // Load previously saved avatar from disk
    if (user.avatarPath != null && user.avatarPath!.isNotEmpty) {
      final f = File(user.avatarPath!);
      if (f.existsSync()) _avatarFile = f;
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _emailController.dispose();
    super.dispose();
  }

  Future<void> _pickAvatar() async {
    final pick = widget.pickImagePath ??
        () async => (await _picker.pickImage(
              source: ImageSource.gallery,
              imageQuality: 80,
              maxWidth: 512,
            ))
                ?.path;
    final path = await pick();
    if (path == null || !mounted) return;
    // Preview only: leaving without Save Changes keeps the old picture.
    setState(() {
      _avatarFile = File(path);
      _pendingAvatar = File(path);
    });
  }

  Future<void> _saveChanges(bool isAr) async {
    if (_saving) return;
    void show(String message) => ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));

    if (_nameController.text.trim().isEmpty) {
      show(isAr ? 'املأ الحقول المطلوبة' : 'Please fill in required fields');
      return;
    }

    final auth = context.read<AuthCubit>();
    final name = _nameController.text.trim();
    setState(() => _saving = true);
    // The name is saved on the server; skip the request if it is unchanged.
    if (name != auth.state.user?.fullName) {
      final saved = await auth.updateProfile(fullName: name);
      if (!mounted) return;
      if (!saved) {
        setState(() => _saving = false);
        show(isAr
            ? 'لم يتم حفظ التغييرات. تحقق من الاتصال بالخادم وحاول مرة أخرى.'
            : 'Changes were not saved. Check the server connection and try again.');
        return;
      }
    }
    // The picture is kept only on this phone, and only now.
    final avatar = _pendingAvatar;
    if (avatar != null) {
      final saved = await auth.saveAvatar(avatar);
      if (!mounted) return;
      if (!saved) {
        setState(() => _saving = false);
        show(isAr
            ? 'تعذر حفظ الصورة. حاول مرة أخرى.'
            : 'The picture could not be saved. Please try again.');
        return;
      }
      _pendingAvatar = null;
    }
    setState(() => _saving = false);
    show(isAr ? 'تم حفظ الملف الشخصي' : 'Profile saved');
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<LanguageCubit, String>(
      builder: (context, lang) {
        final isAr = lang.contains('ar') || lang.contains('العربية');
        return Scaffold(
          appBar:
              AppBar(title: Text(isAr ? 'تعديل الملف الشخصي' : 'Edit Profile')),
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // ── Profile picture picker ──
                Center(
                  child: GestureDetector(
                    onTap: _pickAvatar,
                    child: Stack(
                      children: [
                        CircleAvatar(
                          radius: 50,
                          backgroundColor:
                              AppColors.primary.withValues(alpha: 0.15),
                          backgroundImage: _avatarFile != null
                              ? FileImage(_avatarFile!)
                              : null,
                          child: _avatarFile == null
                              ? Builder(builder: (context) {
                                  final authState =
                                      context.watch<AuthCubit>().state;
                                  final user =
                                      authState.user ?? MockData.currentUser;
                                  return Text(
                                    user.initials,
                                    style: const TextStyle(
                                      color: AppColors.primary,
                                      fontSize: 28,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  );
                                })
                              : null,
                        ),
                        Positioned(
                          bottom: 2,
                          right: 2,
                          child: Container(
                            padding: const EdgeInsets.all(6),
                            decoration: const BoxDecoration(
                              color: AppColors.primary,
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(Icons.photo_library_outlined,
                                color: Colors.white, size: 16),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                Center(
                  child: TextButton(
                    onPressed: _pickAvatar,
                    child: Text(
                      isAr ? 'تغيير الصورة الشخصية' : 'Change Profile Picture',
                      style: const TextStyle(color: AppColors.primary),
                    ),
                  ),
                ),
                if (_pendingAvatar != null)
                  Center(
                    child: Text(
                      isAr
                          ? 'اضغط "حفظ التغييرات" للاحتفاظ بالصورة الجديدة.'
                          : 'Press Save Changes to keep the new picture.',
                      key: const Key('avatar-pending-note'),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                          fontSize: 12, color: Theme.of(context).hintColor),
                    ),
                  ),
                const SizedBox(height: 12),
                // ── Fields ──
                CustomTextField(
                  label: isAr ? 'الاسم الكامل' : 'Full Name',
                  hint: isAr ? 'الاسم الكامل' : 'Full Name',
                  controller: _nameController,
                ),
                const SizedBox(height: 16),
                CustomTextField(
                  label: isAr ? 'البريد الإلكتروني' : 'Email Address',
                  hint: 'Email address',
                  controller: _emailController,
                  keyboardType: TextInputType.emailAddress,
                  readOnly: true,
                ),
                const SizedBox(height: 6),
                Text(
                  isAr
                      ? 'لا يمكن تغيير البريد الإلكتروني حالياً.'
                      : 'Email address changes are not available yet.',
                  style: TextStyle(
                      fontSize: 12, color: Theme.of(context).hintColor),
                ),
                const SizedBox(height: 28),
                PrimaryButton(
                  label: isAr ? 'حفظ التغييرات' : 'Save Changes',
                  loading: _saving,
                  onPressed: () => _saveChanges(isAr),
                ),
                // ── Danger zone: kept apart from saving and from Sign Out ──
                const SizedBox(height: 40),
                const Divider(),
                const SizedBox(height: 16),
                Text(
                  isAr ? 'حذف الحساب' : 'Delete account',
                  style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: AppColors.critical),
                ),
                const SizedBox(height: 6),
                Text(
                  isAr
                      ? 'يمسح حسابك وكل سجل الفحوصات من الخادم نهائياً. لا يمكن التراجع عن ذلك.'
                      : 'Permanently removes your account and all your scan history from the server. This cannot be undone.',
                  style: TextStyle(
                      fontSize: 12.5, color: Theme.of(context).hintColor),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton(
                    key: const Key('delete-account-button'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.critical,
                      side: const BorderSide(color: AppColors.critical),
                      padding: const EdgeInsets.symmetric(vertical: 14),
                    ),
                    onPressed: _deleting || _saving
                        ? null
                        : () => _confirmDeleteAccount(isAr),
                    child: _deleting
                        ? const SizedBox(
                            height: 20,
                            width: 20,
                            child: CircularProgressIndicator(
                                strokeWidth: 2.4, color: AppColors.critical))
                        : Text(isAr ? 'حذف الحساب' : 'Delete Account'),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _confirmDeleteAccount(bool isAr) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(isAr ? 'حذف الحساب' : 'Delete Account'),
        content: Text(isAr
            ? 'هل أنت متأكد من حذف حسابك نهائياً؟'
            : 'Are you sure you want to permanently delete your account?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(isAr ? 'إلغاء' : 'Cancel',
                style: const TextStyle(color: AppColors.primary)),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(isAr ? 'حذف نهائي' : 'Delete permanently',
                style: const TextStyle(
                    color: AppColors.critical, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _deleting = true);
    final deleted = await context.read<AuthCubit>().deleteAccount();
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context)..hideCurrentSnackBar();
    if (!deleted) {
      setState(() => _deleting = false);
      messenger.showSnackBar(SnackBar(
          content: Text(isAr
              ? 'لم يتم حذف الحساب. تحقق من الاتصال بالخادم وحاول مرة أخرى.'
              : 'The account was not deleted. Check the server connection and try again.')));
      return;
    }
    messenger.showSnackBar(SnackBar(
      content:
          Text(isAr ? 'تم حذف الحساب نهائياً' : 'Account permanently deleted'),
      backgroundColor: AppColors.critical,
    ));
    Navigator.of(context)
        .pushNamedAndRemoveUntil(AppRoutes.login, (route) => false);
  }
}
