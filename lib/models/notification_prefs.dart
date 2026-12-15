import 'models.dart';

enum NotificationCategory {
  orderUpdates,
  inventoryAlerts,
  menuUpdates,
  socialInvites,
  mealEventsAndMemories,
}

/// User-configurable reminder preferences grouped by Tablejo product feature.
class NotificationPreferences {
  final bool masterEnabled;
  final bool orderUpdates;
  final bool inventoryAlerts;
  final bool menuUpdates;
  final bool socialInvites;
  final bool mealEventsAndMemories;

  const NotificationPreferences({
    this.masterEnabled = true,
    this.orderUpdates = true,
    this.inventoryAlerts = true,
    this.menuUpdates = true,
    this.socialInvites = true,
    this.mealEventsAndMemories = true,
  });

  NotificationPreferences copyWith({
    bool? masterEnabled,
    bool? orderUpdates,
    bool? inventoryAlerts,
    bool? menuUpdates,
    bool? socialInvites,
    bool? mealEventsAndMemories,
  }) {
    return NotificationPreferences(
      masterEnabled: masterEnabled ?? this.masterEnabled,
      orderUpdates: orderUpdates ?? this.orderUpdates,
      inventoryAlerts: inventoryAlerts ?? this.inventoryAlerts,
      menuUpdates: menuUpdates ?? this.menuUpdates,
      socialInvites: socialInvites ?? this.socialInvites,
      mealEventsAndMemories: mealEventsAndMemories ?? this.mealEventsAndMemories,
    );
  }

  bool get effectiveOrderUpdates => masterEnabled && orderUpdates;
  bool get effectiveInventoryAlerts => masterEnabled && inventoryAlerts;
  bool get effectiveMenuUpdates => masterEnabled && menuUpdates;
  bool get effectiveSocialInvites => masterEnabled && socialInvites;
  bool get effectiveMealEventsAndMemories => masterEnabled && mealEventsAndMemories;

  int get enabledCategoryCount {
    if (!masterEnabled) return 0;
    var count = 0;
    if (orderUpdates) count++;
    if (inventoryAlerts) count++;
    if (menuUpdates) count++;
    if (socialInvites) count++;
    if (mealEventsAndMemories) count++;
    return count;
  }

  /// Classifies an [AppNotification] into one of the 5 product reminder categories.
  static NotificationCategory classify(AppNotification notice) {
    final text = '${notice.title} ${notice.body}';
    if (text.contains('缺') ||
        text.contains('食材') ||
        text.contains('库存') ||
        text.contains('采购') ||
        text.contains('临期') ||
        text.contains('备菜')) {
      return NotificationCategory.inventoryAlerts;
    }
    if (text.contains('饭局') ||
        text.contains('聚餐') ||
        text.contains('投票') ||
        text.contains('分工') ||
        text.contains('回忆') ||
        text.contains('照片')) {
      return NotificationCategory.mealEventsAndMemories;
    }
    if (text.contains('好友') ||
        text.contains('请客') ||
        text.contains('邀请') ||
        text.contains('许愿') ||
        text.contains('想吃') ||
        text.contains('加入')) {
      return NotificationCategory.socialInvites;
    }
    if (text.contains('上新') || text.contains('新菜')) {
      return NotificationCategory.menuUpdates;
    }
    return NotificationCategory.orderUpdates;
  }

  bool allowsNotification(AppNotification notice) {
    if (!masterEnabled) return false;
    return switch (classify(notice)) {
      NotificationCategory.orderUpdates => orderUpdates,
      NotificationCategory.inventoryAlerts => inventoryAlerts,
      NotificationCategory.menuUpdates => menuUpdates,
      NotificationCategory.socialInvites => socialInvites,
      NotificationCategory.mealEventsAndMemories => mealEventsAndMemories,
    };
  }

  Map<String, dynamic> toJson() => {
        'masterEnabled': masterEnabled,
        'orderUpdates': orderUpdates,
        'inventoryAlerts': inventoryAlerts,
        'menuUpdates': menuUpdates,
        'socialInvites': socialInvites,
        'mealEventsAndMemories': mealEventsAndMemories,
      };

  factory NotificationPreferences.fromJson(
    Map<String, dynamic> json, {
    bool legacyMenuUpdatesFallback = true,
  }) {
    return NotificationPreferences(
      masterEnabled: json['masterEnabled'] as bool? ?? true,
      orderUpdates: json['orderUpdates'] as bool? ?? true,
      inventoryAlerts: json['inventoryAlerts'] as bool? ?? true,
      menuUpdates: json['menuUpdates'] as bool? ?? legacyMenuUpdatesFallback,
      socialInvites: json['socialInvites'] as bool? ?? true,
      mealEventsAndMemories: json['mealEventsAndMemories'] as bool? ?? true,
    );
  }
}
