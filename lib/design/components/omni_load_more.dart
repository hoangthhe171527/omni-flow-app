import 'package:flutter/material.dart';

import '../tokens/tokens.dart';

/// Cuối danh sách khi server còn trang sau: dựng tới đâu (sliver lười — chỉ khi đã
/// cuộn gần cuối) thì tự tải trang sau. Lượt trước hỏng thì thành nút "Thử
/// lại" thay vì tự gọi lại mãi.
class OmniLoadMoreTail extends StatefulWidget {
  const OmniLoadMoreTail({
    super.key,
    required this.failed,
    required this.onLoad,
  });

  final bool failed;
  final VoidCallback onLoad;

  @override
  State<OmniLoadMoreTail> createState() => _OmniLoadMoreTailState();
}

class _OmniLoadMoreTailState extends State<OmniLoadMoreTail> {
  @override
  void initState() {
    super.initState();
    _autoLoad();
  }

  @override
  void didUpdateWidget(OmniLoadMoreTail old) {
    super.didUpdateWidget(old);
    _autoLoad();
  }

  void _autoLoad() {
    if (widget.failed) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.onLoad();
    });
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: OmniSpacing.lg),
      child: Center(
        child: widget.failed
            ? TextButton(onPressed: widget.onLoad, child: const Text('Thử lại'))
            : const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator.adaptive(strokeWidth: 2),
              ),
      ),
    );
  }
}
