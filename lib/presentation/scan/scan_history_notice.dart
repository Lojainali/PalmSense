import 'package:flutter/material.dart';
import '../../logic/auth/auth_state.dart';

/// Shared loading/error feedback; an unavailable history is not an empty one.
class ScanHistoryNotice extends StatelessWidget {
  final ScanHistoryStatus status;
  final bool hasScans;
  final bool isAr;
  final VoidCallback onRetry;

  const ScanHistoryNotice({
    super.key,
    required this.status,
    required this.hasScans,
    required this.isAr,
    required this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    if (status == ScanHistoryStatus.initial ||
        status == ScanHistoryStatus.loading) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 16),
        child: Column(
          children: [
            const LinearProgressIndicator(),
            const SizedBox(height: 8),
            Text(isAr ? 'جارٍ تحميل الفحوصات...' : 'Loading scans...'),
          ],
        ),
      );
    }
    if (status != ScanHistoryStatus.failure) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Column(
        children: [
          const Icon(Icons.cloud_off_outlined),
          const SizedBox(height: 8),
          Text(
            isAr
                ? (hasScans
                    ? 'تعذر تحديث الفحوصات. المعروض هو آخر سجل تم تحميله.'
                    : 'تعذر تحميل الفحوصات. تحقق من الاتصال وحاول مرة أخرى.')
                : (hasScans
                    ? 'Could not refresh scans. Showing the last loaded history.'
                    : 'Could not load scans. Check your connection and try again.'),
            textAlign: TextAlign.center,
          ),
          TextButton.icon(
            onPressed: onRetry,
            icon: const Icon(Icons.refresh),
            label: Text(isAr ? 'إعادة المحاولة' : 'Retry'),
          ),
        ],
      ),
    );
  }
}
