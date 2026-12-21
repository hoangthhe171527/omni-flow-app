import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/domain/industry_vocabulary.dart';
import '../../../../core/error/app_exception.dart';
import '../../../../design/components/components.dart';
import '../../../inventory/inventory.dart';
import '../../application/warranty_providers.dart';
import '../../domain/warranty.dart';
import 'open_claim.dart';
import 'unit_sheet.dart';
import 'warranty_ui.dart';

/// API `WarrantyRules::MAX_FILES`.
const claimMaxFiles = 10;

/// "Tạo yêu cầu bảo hành" cho một cây đã bán; không truyền [unit] thì chọn cây
/// trong tấm. Tạo xong mở yêu cầu đó.
Future<void> createClaim(BuildContext context, {WarrantyUnit? unit}) async {
  final done = await showOmniSheet<OpenClaim>(
    context: context,
    guardInput: true,
    builder: (_) => CreateClaimSheet(unit: unit),
  );
  if (done != null && context.mounted) openWarrantyClaim(context, done.id);
}

class CreateClaimSheet extends ConsumerStatefulWidget {
  const CreateClaimSheet({super.key, this.unit});

  final WarrantyUnit? unit;

  @override
  ConsumerState<CreateClaimSheet> createState() => _CreateClaimSheetState();
}

class _CreateClaimSheetState extends ConsumerState<CreateClaimSheet> {
  late WarrantyUnit? _unit = widget.unit;
  final _fault = TextEditingController();
  final _outReason = TextEditingController();
  final List<KhoFile> _files = [];
  int _charge = 0;
  bool _uploading = false;
  bool _saving = false;
  String? _unitError;
  String? _faultError;

  @override
  void dispose() {
    _fault.dispose();
    _outReason.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    final u = await pickSoldUnit(context);
    if (u == null || !mounted) return;
    setState(() {
      _unit = u;
      _unitError = null;
    });
  }

  Future<void> _addFile() async {
    final source = await showKhoFileSource(context, media: true);
    if (source == null || !mounted) return;
    setState(() => _uploading = true);
    final f = await pickAndUploadKhoFile(context, ref, source);
    if (!mounted) return;
    setState(() {
      _uploading = false;
      if (f != null) _files.add(f);
    });
  }

  Future<void> _editCharge() async {
    final v = await showMoneyKeypad(
      context: context,
      title: 'Báo giá khách',
      initial: _charge,
    );
    if (v != null && mounted) setState(() => _charge = v);
  }

  Future<void> _save() async {
    final unit = _unit;
    final fault = _fault.text.trim();
    final reason = _outReason.text.trim();
    final inTermCharge = unit != null && !unit.state.charged && _charge > 0;
    setState(() {
      _unitError = unit == null ? 'Chọn ${Vocab.unit} cần bảo hành.' : null;
      _faultError = fault.isEmpty ? 'Nhập mô tả lỗi.' : null;
    });
    if (unit == null || fault.isEmpty || _saving) return;
    if (inTermCharge && reason.isEmpty) {
      InvUi.toast(
        context,
        'Nhập lý do ngoài phạm vi bảo hành khi thu phí khách.',
      );
      return;
    }
    setState(() => _saving = true);
    try {
      final c = await openClaim(
        ref,
        unitId: unit.id,
        description: fault,
        files: _files,
        charge: unit.state.charged || _charge > 0 ? _charge : null,
        outOfScopeReason: inTermCharge ? reason : null,
      );
      if (!mounted) return;
      InvUi.toast(context, 'Đã tạo ${c.code}');
      Navigator.of(context).pop((id: c.id, code: c.code));
    } catch (e) {
      if (!mounted) return;
      final fields = e is ValidationException ? e : null;
      final unitError = fields?.firstFor('unit_id');
      final faultError = fields?.firstFor('description');
      setState(() {
        _saving = false;
        _unitError = unitError;
        _faultError = faultError;
      });
      if (unitError == null && faultError == null) {
        InvUi.toast(context, InvUi.error(e));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final u = _unit;
    final open = u?.openClaim;
    return OmniSheetGuard(
      draftKind: 'warranty.create',
      keepDraft: false,
      listenable: _fault,
      isDirty: () => _fault.text.trim().isNotEmpty || _files.isNotEmpty,
      child: OmniSheetBody(
        header: const OmniSheetHeader(title: 'Tạo yêu cầu bảo hành'),
        footer: open != null
            ? FilledButton(
                key: const ValueKey('claim-create-open'),
                onPressed: () => Navigator.of(context).pop(open),
                child: Text('Mở ${open.code}'),
              )
            : FilledButton(
                key: const ValueKey('claim-create-save'),
                onPressed: _saving || _uploading ? null : _save,
                child: Text(_saving ? 'Đang tạo…' : 'Tạo yêu cầu'),
              ),
        children: [
          if (u != null && (open != null || u.state.charged))
            OmniBanner(
              key: const ValueKey('claim-create-warn'),
              tone: OmniBannerTone.warning,
              message: open != null
                  ? '${[u.label, ?u.serial].join(' ')} đang có ${open.code} chưa đóng.'
                  : u.until == null
                  ? 'Không có bảo hành. Sửa có tính tiền khách.'
                  : 'Hết hạn từ ${WarrantyUi.date(u.until)}. Sửa có tính tiền khách.',
            ),
          OmniGroupSection(
            dividerIndent: 14,
            children: [
              OmniGroupRow(
                key: const ValueKey('claim-create-unit'),
                title: Vocab.unitCap,
                value: u == null
                    ? 'Chọn ${Vocab.unit} đã bán'
                    : [u.label, ?u.serial].join(' · '),
                error: _unitError,
                onTap: widget.unit == null ? _pick : null,
              ),
              if (u?.customerName case final name?)
                OmniGroupRow(title: 'Khách hàng', value: name),
              if (u != null)
                OmniGroupRow(
                  title: 'Bảo hành đến',
                  value: WarrantyUi.date(u.until),
                  trailing: WarrantyUi.state(u.state),
                ),
            ],
          ),
          if (open == null)
            OmniGroupSection(
              dividerIndent: 14,
              children: [
                WarrantyTextField(
                  label: 'Mô tả lỗi',
                  controller: _fault,
                  fieldKey: const ValueKey('claim-create-fault'),
                  hint: 'Phím, bàn đạp, tiếng, lúc nào xảy ra',
                  maxLength: 2000,
                  error: _faultError,
                ),
                if (u != null) ...[
                  OmniGroupRow(
                    key: const ValueKey('claim-create-charge'),
                    title: u.state.charged
                        ? 'Báo giá khách'
                        : 'Phí ngoài phạm vi (nếu có)',
                    value: InvUi.vnd(_charge),
                    onTap: _editCharge,
                  ),
                  if (!u.state.charged && _charge > 0)
                    WarrantyTextField(
                      label: 'Lý do ngoài phạm vi bảo hành',
                      controller: _outReason,
                      fieldKey: const ValueKey('claim-create-out-reason'),
                      hint: 'Ví dụ: Rơi vỡ, vào nước, tác động ngoại lực',
                      maxLength: 300,
                    ),
                ],
                for (final f in _files)
                  OmniGroupRow(
                    icon: f.isImage ? LucideIcons.image : LucideIcons.video,
                    title: f.name,
                    trailing: TextButton(
                      style: TextButton.styleFrom(
                        minimumSize: const Size(44, 44),
                      ),
                      onPressed: () => setState(() => _files.remove(f)),
                      child: const Text('Bỏ'),
                    ),
                  ),
                if (_files.length < claimMaxFiles)
                  OmniGroupRow.add(
                    key: const ValueKey('claim-create-file'),
                    icon: LucideIcons.camera,
                    title: _uploading
                        ? 'Đang tải lên…'
                        : 'Chụp hoặc chọn ảnh, video',
                    onTap: _uploading ? () {} : _addFile,
                  ),
              ],
            ),
        ],
      ),
    );
  }
}
