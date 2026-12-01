import 'package:flutter_test/flutter_test.dart';

import 'package:train_tracker_bd/models/admin.dart';

void main() {
  group('RBAC matrix (RolePermissions)', () {
    test('a plain user has no admin permissions', () {
      for (final permission in AdminPermission.values) {
        expect(
          RolePermissions.can(AppRole.user, permission),
          isFalse,
          reason: 'user must not have $permission',
        );
      }
    });

    test('a moderator can moderate and verify, but cannot manage users, data or points',
        () {
      expect(
        RolePermissions.can(
          AppRole.moderator,
          AdminPermission.moderateChat,
        ),
        isTrue,
      );
      expect(
        RolePermissions.can(
          AppRole.moderator,
          AdminPermission.moderateLostFound,
        ),
        isTrue,
      );
      expect(
        RolePermissions.can(
          AppRole.moderator,
          AdminPermission.moderateRatings,
        ),
        isTrue,
      );
      expect(
        RolePermissions.can(
          AppRole.moderator,
          AdminPermission.verifyReports,
        ),
        isTrue,
      );
      expect(
        RolePermissions.can(
          AppRole.moderator,
          AdminPermission.viewDashboard,
        ),
        isTrue,
      );
      expect(
        RolePermissions.can(
          AppRole.moderator,
          AdminPermission.manageUsers,
        ),
        isFalse,
      );
      expect(
        RolePermissions.can(
          AppRole.moderator,
          AdminPermission.blockUsers,
        ),
        isFalse,
      );
      expect(
        RolePermissions.can(
          AppRole.moderator,
          AdminPermission.manageData,
        ),
        isFalse,
      );
      expect(
        RolePermissions.can(
          AppRole.moderator,
          AdminPermission.sendAnnouncements,
        ),
        isFalse,
      );
      expect(
        RolePermissions.can(
          AppRole.moderator,
          AdminPermission.configurePoints,
        ),
        isFalse,
      );
    });

    test('an admin has every permission', () {
      for (final permission in AdminPermission.values) {
        expect(
          RolePermissions.can(AppRole.admin, permission),
          isTrue,
          reason: 'admin must have $permission',
        );
      }
    });

    test('the matrix covers all three roles', () {
      expect(RolePermissions.matrix.keys, containsAll(AppRole.values));
    });
  });

  group('AppRole keys', () {
    test('role keys round-trip', () {
      for (final role in AppRole.values) {
        expect(AppRoleKey.fromKey(role.key), role);
      }
    });

    test('unknown role strings fall back to user', () {
      expect(AppRoleKey.fromKey('superuser'), AppRole.user);
      expect(AppRoleKey.fromKey(null), AppRole.user);
    });
  });
}
