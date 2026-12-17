import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

import '../../routes.dart';

/// Mở chi tiết một yêu cầu bảo hành.
void openWarrantyClaim(BuildContext context, String claimId) =>
    GoRouter.maybeOf(
      context,
    )?.pushNamed(WarrantyRoutes.claim, pathParameters: {'claimId': claimId});
