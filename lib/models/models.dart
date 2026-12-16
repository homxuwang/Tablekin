class AppUser {
  final String id;
  final String email;
  final String displayName;

  const AppUser({
    required this.id,
    required this.email,
    required this.displayName,
  });
}

class Kitchen {
  final int id;
  final String ownerId;
  final String name;
  final String description;
  final String? coverPath;
  final String? avatarPath;
  final String themeId; // retro_bistro | warm_wood | olive_garden
  final String story;
  final String chefBio;
  final String openStatus; // open | reservation | closed
  final String bookingHours;
  final String menuStyle; // list | card
  final String inventoryMode; // light | smart | exact
  final bool isPublic;
  final bool linkIngredients;
  final DateTime createdAt;

  // Optional membership context when fetched via my kitchens
  final int? memberId;
  final String? role;
  final String? myNickname;
  final bool isOwner;

  const Kitchen({
    required this.id,
    required this.ownerId,
    required this.name,
    this.description = '',
    this.coverPath,
    this.avatarPath,
    this.themeId = 'retro_bistro',
    this.story = '',
    this.chefBio = '',
    this.openStatus = 'open',
    this.bookingHours = '',
    this.menuStyle = 'list',
    this.inventoryMode = 'exact',
    this.isPublic = false,
    this.linkIngredients = true,
    required this.createdAt,
    this.memberId,
    this.role,
    this.myNickname,
    this.isOwner = false,
  });

  bool get isLightMode => inventoryMode == 'light' || !linkIngredients;
  bool get isSmartMode => inventoryMode == 'smart';
  bool get isExactMode => !isLightMode && !isSmartMode;

  String get inventoryModeText {
    if (isLightMode) return '轻量模式';
    if (isSmartMode) return '智能模式';
    return '精确模式';
  }

  String get inventoryModeSubtitle {
    if (isLightMode) return '手动标记菜品可做/需买菜，不强制记录克数';
    if (isSmartMode) return '食材仅标有/快用完/没有，自动推荐今日可做菜';
    return '精确追踪余量、预约预留与出餐自动核销';
  }

  bool get isOpenNow => openStatus == 'open';
  bool get isReservationOnly => openStatus == 'reservation';
  bool get isClosed => openStatus == 'closed';

  String get openStatusText {
    switch (openStatus) {
      case 'reservation':
        return '仅接受预约';
      case 'closed':
        return '暂时打烊';
      default:
        return '今日营业';
    }
  }

  String get normalizedRole {
    if (isOwner || role == 'owner') return 'owner';
    if (role == 'chef' || role == 'member') return 'chef';
    if (role == 'guest') return 'guest';
    return '';
  }

  bool get isChef => normalizedRole == 'chef';
  bool get isGuest => normalizedRole == 'guest';
  bool get canManage => isOwner || isChef;

  String get initial => name.trim().isEmpty ? '厨' : name.trim().substring(0, 1);

  String get roleText {
    if (isOwner) return '店主';
    if (isChef) return '共同主厨';
    if (isGuest) return '食客';
    return '访客';
  }

  String get scopeText => isPublic ? '公开厨房' : '私密厨房';

  Kitchen copyWith({
    String? name,
    String? description,
    String? coverPath,
    bool clearCover = false,
    String? avatarPath,
    bool clearAvatar = false,
    String? themeId,
    String? story,
    String? chefBio,
    String? openStatus,
    String? bookingHours,
    String? menuStyle,
    String? inventoryMode,
    bool? isPublic,
    bool? linkIngredients,
    int? memberId,
    String? role,
    String? myNickname,
    bool? isOwner,
  }) {
    final nextMode = inventoryMode ??
        (linkIngredients != null
            ? (linkIngredients ? (this.inventoryMode == 'light' ? 'exact' : this.inventoryMode) : 'light')
            : this.inventoryMode);
    return Kitchen(
      id: id,
      ownerId: ownerId,
      name: name ?? this.name,
      description: description ?? this.description,
      coverPath: clearCover ? null : (coverPath ?? this.coverPath),
      avatarPath: clearAvatar ? null : (avatarPath ?? this.avatarPath),
      themeId: themeId ?? this.themeId,
      story: story ?? this.story,
      chefBio: chefBio ?? this.chefBio,
      openStatus: openStatus ?? this.openStatus,
      bookingHours: bookingHours ?? this.bookingHours,
      menuStyle: menuStyle ?? this.menuStyle,
      inventoryMode: nextMode,
      isPublic: isPublic ?? this.isPublic,
      linkIngredients: nextMode != 'light',
      createdAt: createdAt,
      memberId: memberId ?? this.memberId,
      role: role ?? this.role,
      myNickname: myNickname ?? this.myNickname,
      isOwner: isOwner ?? this.isOwner,
    );
  }

  factory Kitchen.fromJson(
    Map<String, dynamic> json, {
    int? memberId,
    String? role,
    String? myNickname,
    String? currentUserId,
  }) {
    final ownerId = (json['owner_id'] ?? '').toString();
    final linkIng = json['link_ingredients'] != false;
    final rawMode = (json['inventory_mode'] ?? '').toString().trim().toLowerCase();
    final invMode = (rawMode == 'light' || rawMode == 'smart' || rawMode == 'exact')
        ? rawMode
        : (linkIng ? 'exact' : 'light');
    return Kitchen(
      id: (json['id'] as num).toInt(),
      ownerId: ownerId,
      name: (json['name'] ?? '').toString(),
      description: (json['description'] ?? '').toString(),
      coverPath: json['cover_path']?.toString(),
      avatarPath: json['avatar_path']?.toString(),
      themeId: (json['theme_id'] ?? 'retro_bistro').toString(),
      story: (json['story'] ?? '').toString(),
      chefBio: (json['chef_bio'] ?? '').toString(),
      openStatus: (json['open_status'] ?? 'open').toString(),
      bookingHours: (json['booking_hours'] ?? '').toString(),
      menuStyle: (json['menu_style'] ?? 'list').toString(),
      inventoryMode: invMode,
      isPublic: json['is_public'] == true || json['is_public'] == 1,
      linkIngredients: invMode != 'light',
      createdAt: DateTime.tryParse((json['created_at'] ?? '').toString()) ??
          DateTime.now(),
      memberId: memberId,
      role: role,
      myNickname: myNickname,
      isOwner: role == 'owner' ||
          (currentUserId != null && ownerId == currentUserId),
    );
  }
}

class KitchenInvite {
  final int kitchenId;
  final String inviteCode;
  final DateTime? createdAt;
  final DateTime? rotatedAt;

  const KitchenInvite({
    required this.kitchenId,
    required this.inviteCode,
    this.createdAt,
    this.rotatedAt,
  });

  factory KitchenInvite.fromJson(Map<String, dynamic> json) {
    return KitchenInvite(
      kitchenId: (json['kitchen_id'] as num).toInt(),
      inviteCode: (json['invite_code'] ?? '').toString(),
      createdAt: DateTime.tryParse((json['created_at'] ?? '').toString()),
      rotatedAt: DateTime.tryParse((json['rotated_at'] ?? '').toString()),
    );
  }
}

class KitchenInviteLink {
  final int id;
  final int kitchenId;
  final String code;
  final String role; // 'guest' | 'chef'
  final String scope; // 'h5_order' | 'join'
  final String label;
  final DateTime? expiresAt;
  final int? maxUses;
  final int useCount;
  final DateTime? revokedAt;
  final DateTime? createdAt;
  final bool isActive;
  final String shareUrl;

  const KitchenInviteLink({
    required this.id,
    required this.kitchenId,
    required this.code,
    this.role = 'guest',
    this.scope = 'h5_order',
    this.label = '',
    this.expiresAt,
    this.maxUses,
    this.useCount = 0,
    this.revokedAt,
    this.createdAt,
    this.isActive = true,
    this.shareUrl = '',
  });

  bool get isChefInvite => role == 'chef';
  bool get isGuestInvite => role != 'chef';
  String get roleLabel => isChefInvite ? '共同主厨' : '食客点菜';

  factory KitchenInviteLink.fromJson(Map<String, dynamic> json) {
    final revoked = DateTime.tryParse((json['revoked_at'] ?? '').toString());
    final expires = DateTime.tryParse((json['expires_at'] ?? '').toString());
    final maxUses = (json['max_uses'] as num?)?.toInt();
    final useCount = (json['use_count'] as num?)?.toInt() ?? 0;
    final computedActive = revoked == null &&
        (expires == null || expires.isAfter(DateTime.now())) &&
        (maxUses == null || useCount < maxUses);
    return KitchenInviteLink(
      id: (json['id'] as num).toInt(),
      kitchenId: (json['kitchen_id'] as num).toInt(),
      code: (json['code'] ?? '').toString(),
      role: (json['role'] ?? 'guest').toString(),
      scope: (json['scope'] ?? 'h5_order').toString(),
      label: (json['label'] ?? '').toString(),
      expiresAt: expires,
      maxUses: maxUses,
      useCount: useCount,
      revokedAt: revoked,
      createdAt: DateTime.tryParse((json['created_at'] ?? '').toString()),
      isActive: json['is_active'] != null ? json['is_active'] == true : computedActive,
      shareUrl: (json['share_url'] ?? '').toString(),
    );
  }
}

class KitchenMember {
  final int id;
  final int kitchenId;
  final String userId;
  final String role;
  final String nickname;
  final DateTime createdAt;

  const KitchenMember({
    required this.id,
    required this.kitchenId,
    required this.userId,
    required this.role,
    required this.nickname,
    required this.createdAt,
  });

  String get normalizedRole {
    if (role == 'owner') return 'owner';
    if (role == 'chef' || role == 'member') return 'chef';
    return 'guest';
  }

  bool get isOwner => normalizedRole == 'owner';
  bool get isChef => normalizedRole == 'chef';
  bool get isGuest => normalizedRole == 'guest';
  bool get canManage => isOwner || isChef;

  String get roleText {
    if (isOwner) return '店主';
    if (isChef) return '共同主厨';
    return '食客';
  }

  String get displayName => nickname.trim().isEmpty
      ? (isOwner ? '店主' : (isChef ? '共同主厨' : '食客'))
      : nickname.trim();
  String get initial => displayName.substring(0, 1);

  factory KitchenMember.fromJson(Map<String, dynamic> json) {
    return KitchenMember(
      id: (json['id'] as num).toInt(),
      kitchenId: (json['kitchen_id'] as num).toInt(),
      userId: (json['user_id'] ?? '').toString(),
      role: (json['role'] ?? 'member').toString(),
      nickname: (json['nickname'] ?? '').toString(),
      createdAt: DateTime.tryParse((json['created_at'] ?? '').toString()) ??
          DateTime.now(),
    );
  }
}

class Category {
  final int id;
  final int kitchenId;
  final String name;
  final bool isPublic;
  final int sortOrder;

  const Category({
    required this.id,
    required this.kitchenId,
    required this.name,
    this.isPublic = true,
    this.sortOrder = 0,
  });

  Category copyWith({String? name, bool? isPublic, int? sortOrder}) {
    return Category(
      id: id,
      kitchenId: kitchenId,
      name: name ?? this.name,
      isPublic: isPublic ?? this.isPublic,
      sortOrder: sortOrder ?? this.sortOrder,
    );
  }

  factory Category.fromJson(Map<String, dynamic> json) {
    return Category(
      id: (json['id'] as num).toInt(),
      kitchenId: (json['kitchen_id'] as num).toInt(),
      name: (json['name'] ?? '').toString(),
      isPublic: json['is_public'] != false,
      sortOrder: (json['sort_order'] as num?)?.toInt() ?? 0,
    );
  }
}

class Dish {
  final int id;
  final int kitchenId;
  final int? categoryId;
  final String name;
  final String description;
  final String story;
  final String recipe;
  final String? imagePath;
  final List<String> imagePaths;
  final List<String> tags;
  final bool isPublic;
  final bool isRecipePublic;
  final bool isAvailable;
  final bool isSignature;
  final String prepStatus; // ready | need_buy | reservation | unavailable
  final int sortOrder;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  const Dish({
    required this.id,
    required this.kitchenId,
    this.categoryId,
    required this.name,
    this.description = '',
    this.story = '',
    this.recipe = '',
    this.imagePath,
    this.imagePaths = const [],
    this.tags = const [],
    this.isPublic = true,
    this.isRecipePublic = true,
    this.isAvailable = true,
    this.isSignature = false,
    this.prepStatus = 'ready',
    this.sortOrder = 0,
    this.createdAt,
    this.updatedAt,
  });

  String get prepStatusText {
    switch (prepStatus) {
      case 'need_buy':
        return '需买菜';
      case 'reservation':
        return '接受预约';
      case 'unavailable':
        return '暂不可做';
      default:
        return '今日可做';
    }
  }

  String get initial => name.trim().isEmpty ? '菜' : name.trim().substring(0, 1);

  List<String> get allImages {
    if (imagePaths.isNotEmpty) return imagePaths;
    if (imagePath != null && imagePath!.isNotEmpty) return [imagePath!];
    return const [];
  }

  String? get coverImage => allImages.isNotEmpty ? allImages.first : null;

  Dish copyWith({
    int? categoryId,
    bool clearCategory = false,
    String? name,
    String? description,
    String? story,
    String? recipe,
    String? imagePath,
    List<String>? imagePaths,
    List<String>? tags,
    bool? isPublic,
    bool? isRecipePublic,
    bool? isAvailable,
    bool? isSignature,
    String? prepStatus,
    int? sortOrder,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return Dish(
      id: id,
      kitchenId: kitchenId,
      categoryId: clearCategory ? null : (categoryId ?? this.categoryId),
      name: name ?? this.name,
      description: description ?? this.description,
      story: story ?? this.story,
      recipe: recipe ?? this.recipe,
      imagePath: imagePath ?? this.imagePath,
      imagePaths: imagePaths ?? this.imagePaths,
      tags: tags ?? this.tags,
      isPublic: isPublic ?? this.isPublic,
      isRecipePublic: isRecipePublic ?? this.isRecipePublic,
      isAvailable: isAvailable ?? this.isAvailable,
      isSignature: isSignature ?? this.isSignature,
      prepStatus: prepStatus ?? this.prepStatus,
      sortOrder: sortOrder ?? this.sortOrder,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  factory Dish.fromJson(Map<String, dynamic> json) {
    final rawPaths = (json['image_paths'] as List?)
            ?.map((e) => e.toString())
            .where((e) => e.isNotEmpty)
            .toList() ??
        <String>[];
    final singlePath = json['image_path']?.toString();
    if (rawPaths.isEmpty && singlePath != null && singlePath.isNotEmpty) {
      rawPaths.add(singlePath);
    }
    final rawTags = (json['tags'] as List?)
            ?.map((e) => e.toString().trim())
            .where((e) => e.isNotEmpty)
            .toList() ??
        <String>[];
    return Dish(
      id: (json['id'] as num).toInt(),
      kitchenId: (json['kitchen_id'] as num).toInt(),
      categoryId: (json['category_id'] as num?)?.toInt(),
      name: (json['name'] ?? '').toString(),
      description: (json['description'] ?? '').toString(),
      story: (json['story'] ?? '').toString(),
      recipe: (json['recipe'] ?? '').toString(),
      imagePath: rawPaths.isNotEmpty ? rawPaths.first : null,
      imagePaths: rawPaths,
      tags: rawTags,
      isPublic: json['is_public'] != false,
      isRecipePublic: json['is_recipe_public'] != false,
      isAvailable: json['is_available'] != false,
      isSignature: json['is_signature'] == true || json['is_signature'] == 1,
      prepStatus: (json['prep_status'] ?? 'ready').toString(),
      sortOrder: (json['sort_order'] as num?)?.toInt() ?? 0,
      createdAt: DateTime.tryParse((json['created_at'] ?? '').toString()),
      updatedAt: DateTime.tryParse((json['updated_at'] ?? '').toString()),
    );
  }
}

class TagCount {
  final String name;
  final int count;

  const TagCount({required this.name, required this.count});
}

class Ingredient {
  final int id;
  final int kitchenId;
  final String name;
  final String unit;
  final double stock;
  final double reservedStock;
  final double alertThreshold;
  final String stockStatus; // in_stock | low | out | unknown
  final DateTime? expiresAt;
  final int sortOrder;

  const Ingredient({
    required this.id,
    required this.kitchenId,
    required this.name,
    required this.unit,
    required this.stock,
    this.reservedStock = 0,
    this.alertThreshold = 0,
    this.stockStatus = 'in_stock',
    this.expiresAt,
    this.sortOrder = 0,
  });

  double get availableStock => (stock - reservedStock) < 0 ? 0 : (stock - reservedStock);
  String get reservedText => _formatNum(reservedStock);
  String get availableText => _formatNum(availableStock);

  String get stockStatusText {
    switch (stockStatus) {
      case 'low':
        return '快用完';
      case 'out':
        return '没有了';
      case 'unknown':
        return '不确定';
      default:
        return '家里有';
    }
  }

  bool get isLow => stockStatus == 'low' || (alertThreshold > 0 && availableStock <= alertThreshold);

  int? get daysUntilExpiry {
    final exp = expiresAt;
    if (exp == null) return null;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final target = DateTime(exp.year, exp.month, exp.day);
    return target.difference(today).inDays;
  }

  bool get isExpired {
    final d = daysUntilExpiry;
    return d != null && d < 0;
  }

  bool get isExpiringSoon {
    final d = daysUntilExpiry;
    return d != null && d >= 0 && d <= 2;
  }

  String get expiryDateText {
    final exp = expiresAt;
    if (exp == null) return '';
    final m = exp.month.toString().padLeft(2, '0');
    final d = exp.day.toString().padLeft(2, '0');
    return '${exp.year}-$m-$d';
  }

  String get expiryStatusText {
    final d = daysUntilExpiry;
    if (d == null) return '';
    if (d < 0) return '已过期 ${-d} 天';
    if (d == 0) return '今天过期';
    if (d == 1) return '明天过期';
    if (d == 2) return '后天过期';
    return '$expiryDateText 到期';
  }

  String get stockText => _formatNum(stock);
  String get alertText => _formatNum(alertThreshold);

  Ingredient copyWith({
    String? name,
    String? unit,
    double? stock,
    double? reservedStock,
    double? alertThreshold,
    String? stockStatus,
    DateTime? expiresAt,
    bool clearExpiresAt = false,
    int? sortOrder,
  }) {
    return Ingredient(
      id: id,
      kitchenId: kitchenId,
      name: name ?? this.name,
      unit: unit ?? this.unit,
      stock: stock ?? this.stock,
      reservedStock: reservedStock ?? this.reservedStock,
      alertThreshold: alertThreshold ?? this.alertThreshold,
      stockStatus: stockStatus ?? this.stockStatus,
      expiresAt: clearExpiresAt ? null : (expiresAt ?? this.expiresAt),
      sortOrder: sortOrder ?? this.sortOrder,
    );
  }

  factory Ingredient.fromJson(Map<String, dynamic> json) {
    final st = (json['stock'] as num?)?.toDouble() ?? 0;
    final alert = (json['alert_threshold'] as num?)?.toDouble() ?? 0;
    final rawStatus = (json['stock_status'] ?? '').toString().trim().toLowerCase();
    final derivedStatus = (rawStatus == 'in_stock' || rawStatus == 'low' || rawStatus == 'out' || rawStatus == 'unknown')
        ? rawStatus
        : (st <= 0 ? 'out' : (alert > 0 && st <= alert ? 'low' : 'in_stock'));
    return Ingredient(
      id: (json['id'] as num).toInt(),
      kitchenId: (json['kitchen_id'] as num).toInt(),
      name: (json['name'] ?? '').toString(),
      unit: (json['unit'] ?? '份').toString(),
      stock: st,
      reservedStock: (json['reserved_stock'] as num?)?.toDouble() ?? 0,
      alertThreshold: alert,
      stockStatus: derivedStatus,
      expiresAt: DateTime.tryParse((json['expires_at'] ?? '').toString()),
      sortOrder: (json['sort_order'] as num?)?.toInt() ?? 0,
    );
  }
}

class DishIngredient {
  final int? id;
  final int kitchenId;
  final int dishId;
  final int ingredientId;
  final double amount;

  const DishIngredient({
    this.id,
    required this.kitchenId,
    required this.dishId,
    required this.ingredientId,
    required this.amount,
  });

  factory DishIngredient.fromJson(Map<String, dynamic> json) {
    return DishIngredient(
      id: (json['id'] as num?)?.toInt(),
      kitchenId: (json['kitchen_id'] as num).toInt(),
      dishId: (json['dish_id'] as num).toInt(),
      ingredientId: (json['ingredient_id'] as num).toInt(),
      amount: (json['amount'] as num).toDouble(),
    );
  }
}

class StockLog {
  final int id;
  final int ingredientId;
  final String mode;
  final double change;
  final double balance;
  final String reason;
  final DateTime createdAt;

  const StockLog({
    required this.id,
    required this.ingredientId,
    required this.mode,
    required this.change,
    required this.balance,
    required this.reason,
    required this.createdAt,
  });

  bool get isPositive => change >= 0;
  String get changeText => '${change >= 0 ? '+' : ''}${_formatNum(change)}';
  String get balanceText => '余 ${_formatNum(balance)}';

  factory StockLog.fromJson(Map<String, dynamic> json) {
    return StockLog(
      id: (json['id'] as num).toInt(),
      ingredientId: (json['ingredient_id'] as num).toInt(),
      mode: (json['mode'] ?? 'delta').toString(),
      change: (json['change'] as num?)?.toDouble() ?? 0,
      balance: (json['balance'] as num?)?.toDouble() ?? 0,
      reason: (json['reason'] ?? '用量变动').toString(),
      createdAt: DateTime.tryParse((json['created_at'] ?? '').toString()) ??
          DateTime.now(),
    );
  }
}

class OrderItem {
  final int id;
  final int orderId;
  final int? dishId;
  final String dishName;
  final int quantity;

  const OrderItem({
    required this.id,
    required this.orderId,
    this.dishId,
    required this.dishName,
    required this.quantity,
  });

  factory OrderItem.fromJson(Map<String, dynamic> json) {
    return OrderItem(
      id: (json['id'] as num).toInt(),
      orderId: (json['order_id'] as num).toInt(),
      dishId: (json['dish_id'] as num?)?.toInt(),
      dishName: (json['dish_name'] ?? '').toString(),
      quantity: (json['quantity'] as num?)?.toInt() ?? 1,
    );
  }
}

enum OrderTone { wait, ack, doing, done, off }

class OrderStatusInfo {
  final String key;
  final String text;
  final OrderTone tone;

  const OrderStatusInfo({
    required this.key,
    required this.text,
    required this.tone,
  });
}

class OrderStep {
  final String key;
  final String label;
  final DateTime? at;
  final bool done;

  const OrderStep({
    required this.key,
    required this.label,
    this.at,
    required this.done,
  });
}

class KitchenOrder {
  final int id;
  final int kitchenId;
  final String ownerId;
  final String dinerId;
  final String dinerName;
  final String status; // pending, accepted, done, rejected, cancelled
  final String note;
  final String rejectReason;
  final String orderDate; // YYYY-MM-DD
  final String mealTimeType; // asap, point, range
  final String? mealTimeStart;
  final String? mealTimeEnd;
  final DateTime? ackedAt;
  final DateTime? decidedAt;
  final DateTime? doneAt;
  final DateTime? cancelledAt;
  final DateTime createdAt;

  // Hydrated fields
  final List<OrderItem> items;
  final String kitchenName;

  const KitchenOrder({
    required this.id,
    required this.kitchenId,
    required this.ownerId,
    required this.dinerId,
    required this.dinerName,
    required this.status,
    this.note = '',
    this.rejectReason = '',
    required this.orderDate,
    this.mealTimeType = 'asap',
    this.mealTimeStart,
    this.mealTimeEnd,
    this.ackedAt,
    this.decidedAt,
    this.doneAt,
    this.cancelledAt,
    required this.createdAt,
    this.items = const [],
    this.kitchenName = '',
  });

  int get totalPortions =>
      items.fold<int>(0, (sum, item) => sum + item.quantity);

  String get dishesSummary =>
      items.map((e) => '${e.dishName}×${e.quantity}').join('、');

  bool get isOngoing => status == 'pending' || status == 'accepted';

  OrderStatusInfo get statusInfo {
    if (status == 'pending' && ackedAt != null) {
      return const OrderStatusInfo(
        key: 'acked',
        text: '已看',
        tone: OrderTone.ack,
      );
    }
    switch (status) {
      case 'pending':
        return const OrderStatusInfo(
          key: 'pending',
          text: '待回复',
          tone: OrderTone.wait,
        );
      case 'accepted':
        return const OrderStatusInfo(
          key: 'accepted',
          text: '正在做',
          tone: OrderTone.doing,
        );
      case 'done':
        return const OrderStatusInfo(
          key: 'done',
          text: '已做好',
          tone: OrderTone.done,
        );
      case 'rejected':
        return const OrderStatusInfo(
          key: 'rejected',
          text: '做不了',
          tone: OrderTone.off,
        );
      case 'cancelled':
        return const OrderStatusInfo(
          key: 'cancelled',
          text: '已撤回',
          tone: OrderTone.off,
        );
      default:
        return OrderStatusInfo(
          key: status,
          text: status,
          tone: OrderTone.wait,
        );
    }
  }

  List<OrderStep> get steps {
    if (status == 'cancelled') {
      return [
        OrderStep(key: 'sent', label: '已发送', at: createdAt, done: true),
        OrderStep(
          key: 'cancelled',
          label: '已撤回',
          at: cancelledAt,
          done: true,
        ),
      ];
    }
    if (status == 'rejected') {
      return [
        OrderStep(key: 'sent', label: '已发送', at: createdAt, done: true),
        if (ackedAt != null)
          OrderStep(key: 'acked', label: '对方已看', at: ackedAt, done: true),
        OrderStep(
          key: 'rejected',
          label: '暂做不了',
          at: decidedAt,
          done: true,
        ),
      ];
    }
    final accepted = status == 'accepted' || status == 'done';
    return [
      OrderStep(key: 'sent', label: '已发送', at: createdAt, done: true),
      OrderStep(
        key: 'acked',
        label: '对方已看',
        at: ackedAt,
        done: ackedAt != null || accepted,
      ),
      OrderStep(
        key: 'accepted',
        label: '开始制作',
        at: decidedAt,
        done: accepted,
      ),
      OrderStep(
        key: 'done',
        label: '已做好',
        at: doneAt,
        done: status == 'done',
      ),
    ];
  }

  KitchenOrder copyWith({
    String? status,
    String? rejectReason,
    DateTime? ackedAt,
    DateTime? decidedAt,
    DateTime? doneAt,
    DateTime? cancelledAt,
    List<OrderItem>? items,
    String? kitchenName,
  }) {
    return KitchenOrder(
      id: id,
      kitchenId: kitchenId,
      ownerId: ownerId,
      dinerId: dinerId,
      dinerName: dinerName,
      status: status ?? this.status,
      note: note,
      rejectReason: rejectReason ?? this.rejectReason,
      orderDate: orderDate,
      mealTimeType: mealTimeType,
      mealTimeStart: mealTimeStart,
      mealTimeEnd: mealTimeEnd,
      ackedAt: ackedAt ?? this.ackedAt,
      decidedAt: decidedAt ?? this.decidedAt,
      doneAt: doneAt ?? this.doneAt,
      cancelledAt: cancelledAt ?? this.cancelledAt,
      createdAt: createdAt,
      items: items ?? this.items,
      kitchenName: kitchenName ?? this.kitchenName,
    );
  }

  factory KitchenOrder.fromJson(
    Map<String, dynamic> json, {
    List<OrderItem> items = const [],
    String kitchenName = '',
  }) {
    return KitchenOrder(
      id: (json['id'] as num).toInt(),
      kitchenId: (json['kitchen_id'] as num).toInt(),
      ownerId: (json['owner_id'] ?? '').toString(),
      dinerId: (json['diner_id'] ?? '').toString(),
      dinerName: (json['diner_name'] ?? '朋友').toString(),
      status: (json['status'] ?? 'pending').toString(),
      note: (json['note'] ?? '').toString(),
      rejectReason: (json['reject_reason'] ?? '').toString(),
      orderDate: (json['order_date'] ?? '').toString(),
      mealTimeType: (json['meal_time_type'] ?? 'asap').toString(),
      mealTimeStart: json['meal_time_start']?.toString(),
      mealTimeEnd: json['meal_time_end']?.toString(),
      ackedAt: DateTime.tryParse((json['acked_at'] ?? '').toString()),
      decidedAt: DateTime.tryParse((json['decided_at'] ?? '').toString()),
      doneAt: DateTime.tryParse((json['done_at'] ?? '').toString()),
      cancelledAt: DateTime.tryParse((json['cancelled_at'] ?? '').toString()),
      createdAt: DateTime.tryParse((json['created_at'] ?? '').toString()) ??
          DateTime.now(),
      items: items,
      kitchenName: kitchenName,
    );
  }
}

class ShortageAlert {
  final int id;
  final int kitchenId;
  final String dinerName;
  final String dishName;
  final String ingredientName;
  final double needed;
  final double stock;
  final bool isRead;
  final DateTime createdAt;

  const ShortageAlert({
    required this.id,
    required this.kitchenId,
    required this.dinerName,
    required this.dishName,
    required this.ingredientName,
    required this.needed,
    required this.stock,
    this.isRead = false,
    required this.createdAt,
  });

  factory ShortageAlert.fromJson(Map<String, dynamic> json) {
    return ShortageAlert(
      id: (json['id'] as num).toInt(),
      kitchenId: (json['kitchen_id'] as num).toInt(),
      dinerName: (json['diner_name'] ?? '朋友').toString(),
      dishName: (json['dish_name'] ?? '菜品').toString(),
      ingredientName: (json['ingredient_name'] ?? '食材').toString(),
      needed: (json['needed'] as num?)?.toDouble() ?? 0,
      stock: (json['stock'] as num?)?.toDouble() ?? 0,
      isRead: json['is_read'] == true,
      createdAt: DateTime.tryParse((json['created_at'] ?? '').toString()) ??
          DateTime.now(),
    );
  }
}

class AppNotification {
  final int id;
  final int? kitchenId;
  final int? orderId;
  final String title;
  final String body;
  final bool isRead;
  final DateTime createdAt;

  const AppNotification({
    required this.id,
    this.kitchenId,
    this.orderId,
    required this.title,
    this.body = '',
    this.isRead = false,
    required this.createdAt,
  });

  factory AppNotification.fromJson(Map<String, dynamic> json) {
    return AppNotification(
      id: (json['id'] as num).toInt(),
      kitchenId: (json['kitchen_id'] as num?)?.toInt(),
      orderId: (json['order_id'] as num?)?.toInt(),
      title: (json['title'] ?? '').toString(),
      body: (json['body'] ?? '').toString(),
      isRead: json['is_read'] == true,
      createdAt: DateTime.tryParse((json['created_at'] ?? '').toString()) ??
          DateTime.now(),
    );
  }
}

class KitchenBadge {
  final int pending;
  final int alerts;

  const KitchenBadge({this.pending = 0, this.alerts = 0});
}

class CartEntry {
  final Dish dish;
  final int count;

  const CartEntry({required this.dish, required this.count});
}

class DishShortageDetail {
  final int ingredientId;
  final String ingredientName;
  final String unit;
  final double needed;
  final double stock;
  final double short;
  final String dishes;

  const DishShortageDetail({
    required this.ingredientId,
    required this.ingredientName,
    required this.unit,
    required this.needed,
    required this.stock,
    required this.short,
    this.dishes = '',
  });
}

class DishAvailability {
  final bool hasRecipe;
  final int? canMake;
  final List<DishShortageDetail> lacks;
  final List<Ingredient> expiredIngredients;
  final List<Ingredient> expiringSoonIngredients;
  final bool expiredFlag;
  final bool expiringSoonFlag;

  const DishAvailability({
    required this.hasRecipe,
    required this.canMake,
    this.lacks = const [],
    this.expiredIngredients = const [],
    this.expiringSoonIngredients = const [],
    this.expiredFlag = false,
    this.expiringSoonFlag = false,
  });

  bool get soldOut => canMake != null && canMake! <= 0;
  bool get hasExpired => expiredFlag || expiredIngredients.isNotEmpty;
  bool get hasExpiringSoon => expiringSoonFlag || expiringSoonIngredients.isNotEmpty;
  bool get blocked => soldOut || hasExpired;

  String get text {
    if (hasExpired && soldOut) return '食材过期且不足';
    if (hasExpired) return '食材已过期';
    if (soldOut) return '食材不足';
    if (hasExpiringSoon) {
      return canMake != null ? '食材临期 · 还能做 $canMake 份' : '食材临期';
    }
    if (canMake == null) return '';
    return '还能做 $canMake 份';
  }
}

class OrderAvailabilityCheck {
  final bool ok;
  final List<DishShortageDetail> problems;
  final List<Ingredient> expiredIngredients;
  final List<Ingredient> expiringSoonIngredients;

  const OrderAvailabilityCheck({
    required this.ok,
    this.problems = const [],
    this.expiredIngredients = const [],
    this.expiringSoonIngredients = const [],
  });

  bool get hasExpired => expiredIngredients.isNotEmpty;
  bool get hasShortage => problems.isNotEmpty;
}

class AcceptOrderResult {
  final bool ok;
  final List<DishShortageDetail> problems;
  final bool isReservation;
  final int reservedCount;
  final int shoppingAdded;

  const AcceptOrderResult({
    required this.ok,
    this.problems = const [],
    this.isReservation = false,
    this.reservedCount = 0,
    this.shoppingAdded = 0,
  });
}

class DishRating {
  final int id;
  final int kitchenId;
  final int dishId;
  final int? orderId;
  final String userId;
  final String raterName;
  final int score; // 1..5
  final String comment;
  final DateTime createdAt;

  const DishRating({
    required this.id,
    required this.kitchenId,
    required this.dishId,
    this.orderId,
    required this.userId,
    required this.raterName,
    required this.score,
    this.comment = '',
    required this.createdAt,
  });

  factory DishRating.fromJson(Map<String, dynamic> json) {
    return DishRating(
      id: (json['id'] as num).toInt(),
      kitchenId: (json['kitchen_id'] as num).toInt(),
      dishId: (json['dish_id'] as num).toInt(),
      orderId: (json['order_id'] as num?)?.toInt(),
      userId: (json['user_id'] ?? '').toString(),
      raterName: (json['rater_name'] ?? '朋友').toString(),
      score: ((json['score'] as num?)?.toInt() ?? 5).clamp(1, 5),
      comment: (json['comment'] ?? '').toString(),
      createdAt: DateTime.tryParse((json['created_at'] ?? '').toString()) ??
          DateTime.now(),
    );
  }
}

class DishStats {
  final int dishId;
  final int kitchenId;
  final String dishName;
  final String kitchenName;
  final double avgScore;
  final int ratingCount;
  final int orderCount;

  const DishStats({
    required this.dishId,
    required this.kitchenId,
    required this.dishName,
    required this.kitchenName,
    this.avgScore = 0,
    this.ratingCount = 0,
    this.orderCount = 0,
  });

  String get avgText => ratingCount > 0 ? avgScore.toStringAsFixed(1) : '--';
}

class KitchenRatingSummary {
  final int kitchenId;
  final String kitchenName;
  final double avgScore;
  final int ratingCount;
  final int totalOrders;
  final int dishCount;

  const KitchenRatingSummary({
    required this.kitchenId,
    required this.kitchenName,
    this.avgScore = 0,
    this.ratingCount = 0,
    this.totalOrders = 0,
    this.dishCount = 0,
  });

  String get avgText => ratingCount > 0 ? avgScore.toStringAsFixed(1) : '--';
}

// ---------- Phase 3: AI Quick Menu Creation Models ----------

class AiServiceStatus {
  final bool configured;
  final String provider;
  final String textModel;
  final String visionModel;
  final int dailyQuota;
  final int usedToday;
  final int remainingToday;

  const AiServiceStatus({
    this.configured = false,
    this.provider = 'fallback',
    this.textModel = 'local-culinary-parser-v1',
    this.visionModel = 'local-vision-fallback-v1',
    this.dailyQuota = 50,
    this.usedToday = 0,
    this.remainingToday = 50,
  });

  factory AiServiceStatus.fromJson(Map<String, dynamic> json) {
    return AiServiceStatus(
      configured: json['configured'] == true,
      provider: (json['provider'] ?? 'fallback').toString(),
      textModel: (json['text_model'] ?? '').toString(),
      visionModel: (json['vision_model'] ?? '').toString(),
      dailyQuota: (json['daily_quota'] as num?)?.toInt() ?? 50,
      usedToday: (json['used_today'] as num?)?.toInt() ?? 0,
      remainingToday: (json['remaining_today'] as num?)?.toInt() ?? 50,
    );
  }
}

class AiSuggestedIngredient {
  final String name;
  final double amount;
  final String unit;

  const AiSuggestedIngredient({
    required this.name,
    required this.amount,
    required this.unit,
  });

  String get displayText => '$name ${_formatNum(amount)}$unit';

  Map<String, dynamic> toJson() => {
        'name': name,
        'amount': amount,
        'unit': unit,
      };

  factory AiSuggestedIngredient.fromJson(Map<String, dynamic> json) {
    return AiSuggestedIngredient(
      name: (json['name'] ?? '').toString(),
      amount: (json['amount'] as num?)?.toDouble() ?? 1,
      unit: (json['unit'] ?? '份').toString(),
    );
  }
}

class AiDishDraft {
  final int id;
  final int batchId;
  final int kitchenId;
  final String name;
  final String categoryName;
  final String description;
  final String recipe;
  final List<String> tags;
  final List<String> imagePaths;
  final List<AiSuggestedIngredient> suggestedIngredients;
  final bool isSignature;
  final double confidence;
  final String status;
  final int? createdDishId;

  const AiDishDraft({
    required this.id,
    required this.batchId,
    required this.kitchenId,
    required this.name,
    this.categoryName = '',
    this.description = '',
    this.recipe = '',
    this.tags = const [],
    this.imagePaths = const [],
    this.suggestedIngredients = const [],
    this.isSignature = false,
    this.confidence = 0.85,
    this.status = 'pending',
    this.createdDishId,
  });

  String? get coverImage => imagePaths.isNotEmpty ? imagePaths.first : null;
  bool get needsReview => confidence < 0.75;

  AiDishDraft copyWith({
    String? name,
    String? categoryName,
    String? description,
    String? recipe,
    List<String>? tags,
    List<String>? imagePaths,
    List<AiSuggestedIngredient>? suggestedIngredients,
    bool? isSignature,
    double? confidence,
    String? status,
  }) {
    return AiDishDraft(
      id: id,
      batchId: batchId,
      kitchenId: kitchenId,
      name: name ?? this.name,
      categoryName: categoryName ?? this.categoryName,
      description: description ?? this.description,
      recipe: recipe ?? this.recipe,
      tags: tags ?? this.tags,
      imagePaths: imagePaths ?? this.imagePaths,
      suggestedIngredients: suggestedIngredients ?? this.suggestedIngredients,
      isSignature: isSignature ?? this.isSignature,
      confidence: confidence ?? this.confidence,
      status: status ?? this.status,
      createdDishId: createdDishId,
    );
  }

  factory AiDishDraft.fromJson(Map<String, dynamic> json) {
    final rawTags = (json['tags'] as List?) ?? const [];
    final rawImages = (json['image_paths'] as List?) ?? const [];
    final rawIngs = (json['suggested_ingredients'] as List?) ?? const [];
    return AiDishDraft(
      id: (json['id'] as num?)?.toInt() ?? 0,
      batchId: (json['batch_id'] as num?)?.toInt() ?? 0,
      kitchenId: (json['kitchen_id'] as num?)?.toInt() ?? 0,
      name: (json['name'] ?? '').toString(),
      categoryName: (json['category_name'] ?? '').toString(),
      description: (json['description'] ?? '').toString(),
      recipe: (json['recipe'] ?? '').toString(),
      tags: rawTags.map((e) => e.toString()).where((e) => e.isNotEmpty).toList(),
      imagePaths: rawImages.map((e) => e.toString()).where((e) => e.isNotEmpty).toList(),
      suggestedIngredients: rawIngs
          .whereType<Map>()
          .map((e) => AiSuggestedIngredient.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
      isSignature: json['is_signature'] == true || json['is_signature'] == 1,
      confidence: (json['confidence'] as num?)?.toDouble() ?? 0.85,
      status: (json['status'] ?? 'pending').toString(),
      createdDishId: (json['created_dish_id'] as num?)?.toInt(),
    );
  }
}

class AiMenuBatch {
  final int id;
  final int kitchenId;
  final String mode; // 'text' | 'photo' | 'batch_photo' | 'recipe_extract'
  final String provider;
  final String model;
  final bool degraded;
  final String warning;
  final String sourceSummary;
  final String status; // 'draft' | 'confirmed' | 'discarded'
  final DateTime createdAt;
  final List<AiDishDraft> drafts;

  const AiMenuBatch({
    required this.id,
    required this.kitchenId,
    required this.mode,
    this.provider = 'fallback',
    this.model = '',
    this.degraded = false,
    this.warning = '',
    this.sourceSummary = '',
    this.status = 'draft',
    required this.createdAt,
    this.drafts = const [],
  });

  String get modeLabel {
    switch (mode) {
      case 'photo':
        return '拍照识菜';
      case 'batch_photo':
        return '批量导图识菜';
      case 'recipe_extract':
        return '菜谱提取';
      default:
        return '一句话建菜';
    }
  }

  factory AiMenuBatch.fromJson(
    Map<String, dynamic> json, {
    List<AiDishDraft>? draftsOverride,
  }) {
    final rawDrafts = (json['drafts'] as List?) ?? const [];
    return AiMenuBatch(
      id: (json['id'] as num).toInt(),
      kitchenId: (json['kitchen_id'] as num).toInt(),
      mode: (json['mode'] ?? 'text').toString(),
      provider: (json['provider'] ?? 'fallback').toString(),
      model: (json['model'] ?? '').toString(),
      degraded: json['degraded'] == true || json['degraded'] == 1,
      warning: (json['warning'] ?? '').toString(),
      sourceSummary: (json['source_summary'] ?? '').toString(),
      status: (json['status'] ?? 'draft').toString(),
      createdAt: DateTime.tryParse((json['created_at'] ?? '').toString()) ?? DateTime.now(),
      drafts: draftsOverride ??
          rawDrafts
              .whereType<Map>()
              .map((e) => AiDishDraft.fromJson(Map<String, dynamic>.from(e)))
              .toList(),
    );
  }
}

class AiGenerationResponse {
  final AiMenuBatch batch;
  final String warning;
  final int dailyQuota;
  final int usedToday;
  final int remainingToday;

  const AiGenerationResponse({
    required this.batch,
    this.warning = '',
    this.dailyQuota = 50,
    this.usedToday = 0,
    this.remainingToday = 50,
  });
}

class AiDraftConfirmItem {
  final int? draftId;
  final String name;
  final String categoryName;
  final String description;
  final String recipe;
  final List<String> tags;
  final List<String> imagePaths;
  final List<AiSuggestedIngredient> suggestedIngredients;
  final bool isSignature;
  final bool linkIngredients;

  const AiDraftConfirmItem({
    this.draftId,
    required this.name,
    this.categoryName = '',
    this.description = '',
    this.recipe = '',
    this.tags = const [],
    this.imagePaths = const [],
    this.suggestedIngredients = const [],
    this.isSignature = false,
    this.linkIngredients = false,
  });

  Map<String, dynamic> toJson() => {
        if (draftId != null) 'draftId': draftId,
        'name': name.trim(),
        'categoryName': categoryName.trim(),
        'description': description.trim(),
        'recipe': recipe.trim(),
        'tags': tags,
        'imagePaths': imagePaths,
        'suggestedIngredients': suggestedIngredients.map((e) => e.toJson()).toList(),
        'isSignature': isSignature,
        'linkIngredients': linkIngredients,
      };
}

class AiConfirmResult {
  final List<Dish> createdDishes;
  final List<Category> createdCategories;
  final int linkedRecipeCount;

  const AiConfirmResult({
    this.createdDishes = const [],
    this.createdCategories = const [],
    this.linkedRecipeCount = 0,
  });
}

// ---------- Phase 4: Prep Recommendations & Multi-Order Procurement Models ----------

class PrepMissingIngredient {
  final int ingredientId;
  final String name;
  final double? shortAmount;
  final String unit;

  const PrepMissingIngredient({
    required this.ingredientId,
    required this.name,
    this.shortAmount,
    this.unit = '',
  });

  factory PrepMissingIngredient.fromJson(Map<String, dynamic> json) {
    return PrepMissingIngredient(
      ingredientId: (json['ingredient_id'] as num?)?.toInt() ?? 0,
      name: (json['name'] ?? '').toString(),
      shortAmount: (json['short'] as num?)?.toDouble(),
      unit: (json['unit'] ?? '').toString(),
    );
  }
}

class PrepRecommendationItem {
  final int dishId;
  final String dishName;
  final String? imagePath;
  final bool isSignature;
  final String prepStatus;
  final String bucket; // expiring_priority | can_make_now | almost_ready | need_buy
  final String reason;
  final int? canMake;
  final List<PrepMissingIngredient> missingIngredients;

  const PrepRecommendationItem({
    required this.dishId,
    required this.dishName,
    this.imagePath,
    this.isSignature = false,
    this.prepStatus = 'ready',
    required this.bucket,
    this.reason = '',
    this.canMake,
    this.missingIngredients = const [],
  });

  factory PrepRecommendationItem.fromJson(Map<String, dynamic> json) {
    final rawMissing = (json['missing_ingredients'] as List?) ?? const [];
    return PrepRecommendationItem(
      dishId: (json['dish_id'] as num).toInt(),
      dishName: (json['dish_name'] ?? '').toString(),
      imagePath: json['image_path']?.toString(),
      isSignature: json['is_signature'] == true || json['is_signature'] == 1,
      prepStatus: (json['prep_status'] ?? 'ready').toString(),
      bucket: (json['bucket'] ?? 'can_make_now').toString(),
      reason: (json['reason'] ?? '').toString(),
      canMake: (json['can_make'] as num?)?.toInt(),
      missingIngredients: rawMissing
          .whereType<Map>()
          .map((e) => PrepMissingIngredient.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
    );
  }
}

class PrepRecommendations {
  final String inventoryMode;
  final List<PrepRecommendationItem> expiringPriority;
  final List<PrepRecommendationItem> canMakeNow;
  final List<PrepRecommendationItem> almostReady;
  final List<PrepRecommendationItem> needBuy;

  const PrepRecommendations({
    this.inventoryMode = 'exact',
    this.expiringPriority = const [],
    this.canMakeNow = const [],
    this.almostReady = const [],
    this.needBuy = const [],
  });

  bool get isEmpty =>
      expiringPriority.isEmpty && canMakeNow.isEmpty && almostReady.isEmpty && needBuy.isEmpty;

  factory PrepRecommendations.fromJson(Map<String, dynamic> json) {
    List<PrepRecommendationItem> parseList(dynamic raw) {
      if (raw is! List) return const [];
      return raw
          .whereType<Map>()
          .map((e) => PrepRecommendationItem.fromJson(Map<String, dynamic>.from(e)))
          .toList();
    }

    return PrepRecommendations(
      inventoryMode: (json['inventory_mode'] ?? 'exact').toString(),
      expiringPriority: parseList(json['expiring_priority']),
      canMakeNow: parseList(json['can_make_now']),
      almostReady: parseList(json['almost_ready']),
      needBuy: parseList(json['need_buy']),
    );
  }
}

class MergedProcurementItem {
  final String key;
  final int? ingredientId;
  final String name;
  final double? amount;
  final String unit;
  final List<int> orderIds;
  final List<String> dishNames;
  final bool unitUnmerged;

  const MergedProcurementItem({
    required this.key,
    this.ingredientId,
    required this.name,
    this.amount,
    this.unit = '',
    this.orderIds = const [],
    this.dishNames = const [],
    this.unitUnmerged = false,
  });

  String get quantityText {
    if (amount == null || amount! <= 0) return unit.isNotEmpty ? unit : '适量';
    return '${_formatNum(amount!)}$unit';
  }

  factory MergedProcurementItem.fromJson(Map<String, dynamic> json) {
    return MergedProcurementItem(
      key: (json['key'] ?? '').toString(),
      ingredientId: (json['ingredient_id'] as num?)?.toInt(),
      name: (json['name'] ?? '').toString(),
      amount: (json['amount'] as num?)?.toDouble(),
      unit: (json['unit'] ?? '').toString(),
      orderIds: ((json['order_ids'] as List?) ?? const [])
          .map((e) => (e as num).toInt())
          .toList(),
      dishNames: ((json['dish_names'] as List?) ?? const [])
          .map((e) => e.toString())
          .toList(),
      unitUnmerged: json['unit_unmerged'] == true,
    );
  }
}

class ShoppingListItem {
  final int id;
  final int kitchenId;
  final int? ingredientId;
  final String name;
  final double? amount;
  final String unit;
  final String sourceType; // manual | order | shortage
  final List<int> sourceOrderIds;
  final String note;
  final bool checked;

  const ShoppingListItem({
    required this.id,
    required this.kitchenId,
    this.ingredientId,
    required this.name,
    this.amount,
    this.unit = '',
    this.sourceType = 'manual',
    this.sourceOrderIds = const [],
    this.note = '',
    this.checked = false,
  });

  String get quantityText {
    if (amount == null || amount! <= 0) return unit.isNotEmpty ? unit : '';
    return '${_formatNum(amount!)}$unit';
  }

  ShoppingListItem copyWith({
    double? amount,
    String? unit,
    String? note,
    bool? checked,
  }) {
    return ShoppingListItem(
      id: id,
      kitchenId: kitchenId,
      ingredientId: ingredientId,
      name: name,
      amount: amount ?? this.amount,
      unit: unit ?? this.unit,
      sourceType: sourceType,
      sourceOrderIds: sourceOrderIds,
      note: note ?? this.note,
      checked: checked ?? this.checked,
    );
  }

  factory ShoppingListItem.fromJson(Map<String, dynamic> json) {
    return ShoppingListItem(
      id: (json['id'] as num).toInt(),
      kitchenId: (json['kitchen_id'] as num).toInt(),
      ingredientId: (json['ingredient_id'] as num?)?.toInt(),
      name: (json['name'] ?? '').toString(),
      amount: (json['amount'] as num?)?.toDouble(),
      unit: (json['unit'] ?? '').toString(),
      sourceType: (json['source_type'] ?? 'manual').toString(),
      sourceOrderIds: ((json['source_order_ids'] as List?) ?? const [])
          .map((e) => (e as num).toInt())
          .toList(),
      note: (json['note'] ?? '').toString(),
      checked: json['checked'] == true || json['checked'] == 1,
    );
  }
}

class ShoppingListBundle {
  final String inventoryMode;
  final int activeOrderCount;
  final List<MergedProcurementItem> mergedOrderNeeds;
  final List<ShoppingListItem> items;

  const ShoppingListBundle({
    this.inventoryMode = 'exact',
    this.activeOrderCount = 0,
    this.mergedOrderNeeds = const [],
    this.items = const [],
  });
}

// ---------- Phase 5: Friends, Wishes, Treat Invitations & Dish Reactions Models ----------

class FriendRecord {
  final int id;
  final String friendUserId;
  final String displayName;
  final String friendCode;
  final String status; // pending | accepted
  final String note;
  final bool isIncoming;
  final DateTime createdAt;

  const FriendRecord({
    required this.id,
    required this.friendUserId,
    required this.displayName,
    this.friendCode = '',
    this.status = 'accepted',
    this.note = '',
    this.isIncoming = false,
    required this.createdAt,
  });

  String get initial => displayName.trim().isEmpty ? '友' : displayName.trim().substring(0, 1);

  factory FriendRecord.fromJson(Map<String, dynamic> json) {
    return FriendRecord(
      id: (json['id'] as num).toInt(),
      friendUserId: (json['friend_user_id'] ?? '').toString(),
      displayName: (json['display_name'] ?? '朋友').toString(),
      friendCode: (json['friend_code'] ?? '').toString(),
      status: (json['status'] ?? 'accepted').toString(),
      note: (json['note'] ?? '').toString(),
      isIncoming: json['is_incoming'] == true,
      createdAt: DateTime.tryParse((json['created_at'] ?? '').toString()) ?? DateTime.now(),
    );
  }
}

class BlockedUser {
  final String userId;
  final String displayName;
  final DateTime createdAt;

  const BlockedUser({
    required this.userId,
    required this.displayName,
    required this.createdAt,
  });

  factory BlockedUser.fromJson(Map<String, dynamic> json) {
    return BlockedUser(
      userId: (json['user_id'] ?? '').toString(),
      displayName: (json['display_name'] ?? '已屏蔽用户').toString(),
      createdAt: DateTime.tryParse((json['created_at'] ?? '').toString()) ?? DateTime.now(),
    );
  }
}

class FriendsBundle {
  final String myFriendCode;
  final List<FriendRecord> friends;
  final List<FriendRecord> incomingRequests;
  final List<FriendRecord> outgoingRequests;
  final List<BlockedUser> blockedUsers;

  const FriendsBundle({
    this.myFriendCode = '',
    this.friends = const [],
    this.incomingRequests = const [],
    this.outgoingRequests = const [],
    this.blockedUsers = const [],
  });
}

class VisitKitchensBundle {
  final List<Kitchen> friendKitchens;
  final List<Kitchen> joinedKitchens;
  final List<Kitchen> myKitchens;

  const VisitKitchensBundle({
    this.friendKitchens = const [],
    this.joinedKitchens = const [],
    this.myKitchens = const [],
  });
}

class SocialFeedEvent {
  final String id;
  final String kind; // new_dish | wish | treat_invite | rating
  final int kitchenId;
  final String kitchenName;
  final int? dishId;
  final String actorName;
  final String title;
  final String subtitle;
  final DateTime createdAt;

  const SocialFeedEvent({
    required this.id,
    required this.kind,
    required this.kitchenId,
    this.kitchenName = '',
    this.dishId,
    this.actorName = '',
    required this.title,
    this.subtitle = '',
    required this.createdAt,
  });

  factory SocialFeedEvent.fromJson(Map<String, dynamic> json) {
    return SocialFeedEvent(
      id: (json['id'] ?? '').toString(),
      kind: (json['kind'] ?? 'new_dish').toString(),
      kitchenId: (json['kitchen_id'] as num?)?.toInt() ?? 0,
      kitchenName: (json['kitchen_name'] ?? '').toString(),
      dishId: (json['dish_id'] as num?)?.toInt(),
      actorName: (json['actor_name'] ?? '').toString(),
      title: (json['title'] ?? '').toString(),
      subtitle: (json['subtitle'] ?? '').toString(),
      createdAt: DateTime.tryParse((json['created_at'] ?? '').toString()) ?? DateTime.now(),
    );
  }
}

class DishWish {
  final int id;
  final int kitchenId;
  final String kitchenName;
  final String requesterId;
  final String requesterName;
  final int? dishId;
  final String dishName;
  final String note;
  final String? preferredDate;
  final String status; // pending | accepted | deferred | declined | fulfilled
  final String chefReply;
  final int? createdDishId;
  final int? createdOrderId;
  final DateTime createdAt;

  const DishWish({
    required this.id,
    required this.kitchenId,
    this.kitchenName = '',
    required this.requesterId,
    required this.requesterName,
    this.dishId,
    required this.dishName,
    this.note = '',
    this.preferredDate,
    this.status = 'pending',
    this.chefReply = '',
    this.createdDishId,
    this.createdOrderId,
    required this.createdAt,
  });

  String get statusLabel {
    switch (status) {
      case 'accepted':
        return '主厨已答应';
      case 'deferred':
        return '改天安排';
      case 'declined':
        return '暂婉拒';
      case 'fulfilled':
        return '已实现';
      default:
        return '等待回复';
    }
  }

  factory DishWish.fromJson(Map<String, dynamic> json) {
    return DishWish(
      id: (json['id'] as num).toInt(),
      kitchenId: (json['kitchen_id'] as num).toInt(),
      kitchenName: (json['kitchen_name'] ?? '').toString(),
      requesterId: (json['requester_id'] ?? '').toString(),
      requesterName: (json['requester_name'] ?? '朋友').toString(),
      dishId: (json['dish_id'] as num?)?.toInt(),
      dishName: (json['dish_name'] ?? '').toString(),
      note: (json['note'] ?? '').toString(),
      preferredDate: json['preferred_date']?.toString(),
      status: (json['status'] ?? 'pending').toString(),
      chefReply: (json['chef_reply'] ?? '').toString(),
      createdDishId: (json['created_dish_id'] as num?)?.toInt(),
      createdOrderId: (json['created_order_id'] as num?)?.toInt(),
      createdAt: DateTime.tryParse((json['created_at'] ?? '').toString()) ?? DateTime.now(),
    );
  }
}

class TreatInvitation {
  final int id;
  final int kitchenId;
  final String kitchenName;
  final String hostId;
  final String hostName;
  final String? inviteeId;
  final String inviteeName;
  final String code;
  final String title;
  final String message;
  final String mealDate;
  final String mealTime;
  final List<int> recommendedDishIds;
  final List<String> recommendedDishNames;
  final String status; // sent | accepted | declined | cancelled
  final String rsvpNote;
  final DateTime createdAt;

  const TreatInvitation({
    required this.id,
    required this.kitchenId,
    this.kitchenName = '',
    required this.hostId,
    required this.hostName,
    this.inviteeId,
    this.inviteeName = '',
    required this.code,
    required this.title,
    this.message = '',
    required this.mealDate,
    this.mealTime = '18:30',
    this.recommendedDishIds = const [],
    this.recommendedDishNames = const [],
    this.status = 'sent',
    this.rsvpNote = '',
    required this.createdAt,
  });

  String get statusLabel {
    switch (status) {
      case 'accepted':
        return '已答应赴约';
      case 'declined':
        return '改天再约';
      case 'cancelled':
        return '已取消';
      default:
        return '待回复';
    }
  }

  factory TreatInvitation.fromJson(Map<String, dynamic> json) {
    return TreatInvitation(
      id: (json['id'] as num).toInt(),
      kitchenId: (json['kitchen_id'] as num).toInt(),
      kitchenName: (json['kitchen_name'] ?? '').toString(),
      hostId: (json['host_id'] ?? '').toString(),
      hostName: (json['host_name'] ?? '主厨').toString(),
      inviteeId: json['invitee_id']?.toString(),
      inviteeName: (json['invitee_name'] ?? '').toString(),
      code: (json['code'] ?? '').toString(),
      title: (json['title'] ?? '').toString(),
      message: (json['message'] ?? '').toString(),
      mealDate: (json['meal_date'] ?? '').toString(),
      mealTime: (json['meal_time'] ?? '18:30').toString(),
      recommendedDishIds: ((json['recommended_dish_ids'] as List?) ?? const [])
          .map((e) => (e as num).toInt())
          .toList(),
      recommendedDishNames: ((json['recommended_dish_names'] as List?) ?? const [])
          .map((e) => e.toString())
          .where((e) => e.isNotEmpty)
          .toList(),
      status: (json['status'] ?? 'sent').toString(),
      rsvpNote: (json['rsvp_note'] ?? '').toString(),
      createdAt: DateTime.tryParse((json['created_at'] ?? '').toString()) ?? DateTime.now(),
    );
  }
}

class TreatInvitationsBundle {
  final List<TreatInvitation> received;
  final List<TreatInvitation> sent;

  const TreatInvitationsBundle({
    this.received = const [],
    this.sent = const [],
  });
}

class DishReactionSummary {
  final int dishId;
  final Map<String, int> counts;
  final Set<String> myReactions;

  const DishReactionSummary({
    required this.dishId,
    this.counts = const {'like': 0, 'favorite': 0, 'yummy': 0, 'want': 0},
    this.myReactions = const {},
  });

  int countOf(String kind) => counts[kind] ?? 0;
  bool isActive(String kind) => myReactions.contains(kind);

  factory DishReactionSummary.fromJson(Map<String, dynamic> json) {
    final rawCounts = json['counts'] is Map ? Map<String, dynamic>.from(json['counts'] as Map) : const <String, dynamic>{};
    final counts = <String, int>{
      'like': (rawCounts['like'] as num?)?.toInt() ?? 0,
      'favorite': (rawCounts['favorite'] as num?)?.toInt() ?? 0,
      'yummy': (rawCounts['yummy'] as num?)?.toInt() ?? 0,
      'want': (rawCounts['want'] as num?)?.toInt() ?? 0,
    };
    final myList = ((json['my_reactions'] as List?) ?? const []).map((e) => e.toString()).toSet();
    return DishReactionSummary(
      dishId: (json['dish_id'] as num?)?.toInt() ?? 0,
      counts: counts,
      myReactions: myList,
    );
  }
}

// ---------- Phase 6: Multi-Person Meal Events & Collaborative Dining Models ----------

class MealEvent {
  final int id;
  final int kitchenId;
  final String kitchenName;
  final String hostId;
  final String hostName;
  final String code;
  final String title;
  final String description;
  final String eventDate;
  final String eventTime;
  final String locationNote;
  final String status; // planning | voting | confirmed | completed | cancelled
  final int? linkedOrderId;
  final int participantCount;
  final DateTime createdAt;

  const MealEvent({
    required this.id,
    required this.kitchenId,
    this.kitchenName = '',
    required this.hostId,
    this.hostName = '主厨',
    required this.code,
    required this.title,
    this.description = '',
    required this.eventDate,
    this.eventTime = '18:30',
    this.locationNote = '',
    this.status = 'planning',
    this.linkedOrderId,
    this.participantCount = 1,
    required this.createdAt,
  });

  bool get isOpenForVoting => status == 'planning' || status == 'voting';
  bool get isConfirmed => status == 'confirmed';
  bool get isCompleted => status == 'completed';
  bool get isCancelled => status == 'cancelled';

  String get statusLabel {
    switch (status) {
      case 'voting':
        return '共同选菜中';
      case 'confirmed':
        return '菜单已敲定';
      case 'completed':
        return '圆满结束';
      case 'cancelled':
        return '已取消';
      default:
        return '筹备中';
    }
  }

  factory MealEvent.fromJson(Map<String, dynamic> json) {
    return MealEvent(
      id: (json['id'] as num).toInt(),
      kitchenId: (json['kitchen_id'] as num).toInt(),
      kitchenName: (json['kitchen_name'] ?? '').toString(),
      hostId: (json['host_id'] ?? '').toString(),
      hostName: (json['host_name'] ?? '主厨').toString(),
      code: (json['code'] ?? '').toString(),
      title: (json['title'] ?? '').toString(),
      description: (json['description'] ?? '').toString(),
      eventDate: (json['event_date'] ?? '').toString(),
      eventTime: (json['event_time'] ?? '18:30').toString(),
      locationNote: (json['location_note'] ?? '').toString(),
      status: (json['status'] ?? 'planning').toString(),
      linkedOrderId: (json['linked_order_id'] as num?)?.toInt(),
      participantCount: (json['participant_count'] as num?)?.toInt() ?? 1,
      createdAt: DateTime.tryParse((json['created_at'] ?? '').toString()) ?? DateTime.now(),
    );
  }
}

class MealParticipant {
  final int id;
  final int eventId;
  final String userId;
  final String displayName;
  final String role; // host | co_host | guest
  final String rsvpStatus; // going | maybe | declined
  final String dietaryNote;

  const MealParticipant({
    required this.id,
    required this.eventId,
    required this.userId,
    required this.displayName,
    this.role = 'guest',
    this.rsvpStatus = 'going',
    this.dietaryNote = '',
  });

  String get rsvpLabel => rsvpStatus == 'going'
      ? '准时赴约'
      : (rsvpStatus == 'maybe' ? '待定' : '暂不参加');

  factory MealParticipant.fromJson(Map<String, dynamic> json) {
    return MealParticipant(
      id: (json['id'] as num).toInt(),
      eventId: (json['event_id'] as num?)?.toInt() ?? 0,
      userId: (json['user_id'] ?? '').toString(),
      displayName: (json['display_name'] ?? '朋友').toString(),
      role: (json['role'] ?? 'guest').toString(),
      rsvpStatus: (json['rsvp_status'] ?? 'going').toString(),
      dietaryNote: (json['dietary_note'] ?? '').toString(),
    );
  }
}

class MealCandidateDish {
  final int id;
  final int eventId;
  final int? dishId;
  final String dishName;
  final String suggestedBy;
  final String suggestedByName;
  final String note;
  final int voteCount;
  final bool myVoted;

  const MealCandidateDish({
    required this.id,
    required this.eventId,
    this.dishId,
    required this.dishName,
    required this.suggestedBy,
    this.suggestedByName = '朋友',
    this.note = '',
    this.voteCount = 0,
    this.myVoted = false,
  });

  factory MealCandidateDish.fromJson(Map<String, dynamic> json) {
    return MealCandidateDish(
      id: (json['id'] as num).toInt(),
      eventId: (json['event_id'] as num?)?.toInt() ?? 0,
      dishId: (json['dish_id'] as num?)?.toInt(),
      dishName: (json['dish_name'] ?? '').toString(),
      suggestedBy: (json['suggested_by'] ?? '').toString(),
      suggestedByName: (json['suggested_by_name'] ?? '朋友').toString(),
      note: (json['note'] ?? '').toString(),
      voteCount: (json['vote_count'] as num?)?.toInt() ?? 0,
      myVoted: json['my_voted'] == true,
    );
  }
}

class MealMenuItem {
  final int id;
  final int eventId;
  final int? dishId;
  final String dishName;
  final int portions;
  final String assignedToName;
  final String note;

  const MealMenuItem({
    required this.id,
    required this.eventId,
    this.dishId,
    required this.dishName,
    this.portions = 1,
    this.assignedToName = '',
    this.note = '',
  });

  Map<String, dynamic> toConfirmJson() => {
        if (dishId != null) 'dishId': dishId,
        'dishName': dishName,
        'portions': portions,
        if (assignedToName.isNotEmpty) 'assignedToName': assignedToName,
        if (note.isNotEmpty) 'note': note,
      };

  factory MealMenuItem.fromJson(Map<String, dynamic> json) {
    return MealMenuItem(
      id: (json['id'] as num?)?.toInt() ?? 0,
      eventId: (json['event_id'] as num?)?.toInt() ?? 0,
      dishId: (json['dish_id'] as num?)?.toInt(),
      dishName: (json['dish_name'] ?? '').toString(),
      portions: (json['portions'] as num?)?.toInt() ?? 1,
      assignedToName: (json['assigned_to_name'] ?? '').toString(),
      note: (json['note'] ?? '').toString(),
    );
  }
}

class MealTask {
  final int id;
  final int eventId;
  final String kind; // bring_dish | buy_ingredient | bring_drink | prep
  final String title;
  final String detail;
  final String? assigneeId;
  final String assigneeName;
  final String status; // open | claimed | done
  final String createdBy;

  const MealTask({
    required this.id,
    required this.eventId,
    this.kind = 'bring_dish',
    required this.title,
    this.detail = '',
    this.assigneeId,
    this.assigneeName = '',
    this.status = 'open',
    required this.createdBy,
  });

  String get kindLabel {
    switch (kind) {
      case 'buy_ingredient':
        return '帮忙买菜';
      case 'bring_drink':
        return '带酒水/水果';
      case 'prep':
        return '帮厨打下手';
      default:
        return '带一道菜';
    }
  }

  factory MealTask.fromJson(Map<String, dynamic> json) {
    return MealTask(
      id: (json['id'] as num).toInt(),
      eventId: (json['event_id'] as num?)?.toInt() ?? 0,
      kind: (json['kind'] ?? 'bring_dish').toString(),
      title: (json['title'] ?? '').toString(),
      detail: (json['detail'] ?? '').toString(),
      assigneeId: json['assignee_id']?.toString(),
      assigneeName: (json['assignee_name'] ?? '').toString(),
      status: (json['status'] ?? 'open').toString(),
      createdBy: (json['created_by'] ?? '').toString(),
    );
  }
}

class MealEventDetail {
  final MealEvent event;
  final bool canManage;
  final List<MealParticipant> participants;
  final List<MealCandidateDish> candidates;
  final List<MealMenuItem> menuItems;
  final List<MealTask> tasks;
  final int reservedCount;
  final int shoppingAdded;

  const MealEventDetail({
    required this.event,
    this.canManage = false,
    this.participants = const [],
    this.candidates = const [],
    this.menuItems = const [],
    this.tasks = const [],
    this.reservedCount = 0,
    this.shoppingAdded = 0,
  });

  factory MealEventDetail.fromJson(Map<String, dynamic> json) {
    return MealEventDetail(
      event: MealEvent.fromJson(Map<String, dynamic>.from(json['event'] as Map)),
      canManage: json['can_manage'] == true,
      participants: ((json['participants'] as List?) ?? const [])
          .whereType<Map>()
          .map((e) => MealParticipant.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
      candidates: ((json['candidates'] as List?) ?? const [])
          .whereType<Map>()
          .map((e) => MealCandidateDish.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
      menuItems: ((json['menu_items'] as List?) ?? const [])
          .whereType<Map>()
          .map((e) => MealMenuItem.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
      tasks: ((json['tasks'] as List?) ?? const [])
          .whereType<Map>()
          .map((e) => MealTask.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
      reservedCount: (json['reserved_count'] as num?)?.toInt() ?? 0,
      shoppingAdded: (json['shopping_added'] as num?)?.toInt() ?? 0,
    );
  }
}

// ---------- Phase 7: Food Memoir & Dining Life Log Models ----------

class MemoryDishItem {
  final int id;
  final int memoryId;
  final int? dishId;
  final String dishName;
  final double? rating;
  final String note;

  const MemoryDishItem({
    this.id = 0,
    this.memoryId = 0,
    this.dishId,
    required this.dishName,
    this.rating,
    this.note = '',
  });

  Map<String, dynamic> toCreateJson() => {
        if (dishId != null) 'dishId': dishId,
        'dishName': dishName,
        if (rating != null) 'rating': rating,
        if (note.isNotEmpty) 'note': note,
      };

  factory MemoryDishItem.fromJson(Map<String, dynamic> json) {
    return MemoryDishItem(
      id: (json['id'] as num?)?.toInt() ?? 0,
      memoryId: (json['memory_id'] as num?)?.toInt() ?? 0,
      dishId: (json['dish_id'] as num?)?.toInt(),
      dishName: (json['dish_name'] ?? '').toString(),
      rating: (json['rating'] as num?)?.toDouble(),
      note: (json['note'] ?? '').toString(),
    );
  }
}

class MemoryParticipant {
  final int id;
  final int memoryId;
  final String? userId;
  final String displayName;
  final String role; // host | diner

  const MemoryParticipant({
    this.id = 0,
    this.memoryId = 0,
    this.userId,
    required this.displayName,
    this.role = 'diner',
  });

  Map<String, dynamic> toCreateJson() => {
        if (userId != null) 'userId': userId,
        'displayName': displayName,
        'role': role,
      };

  factory MemoryParticipant.fromJson(Map<String, dynamic> json) {
    return MemoryParticipant(
      id: (json['id'] as num?)?.toInt() ?? 0,
      memoryId: (json['memory_id'] as num?)?.toInt() ?? 0,
      userId: json['user_id']?.toString(),
      displayName: (json['display_name'] ?? '朋友').toString(),
      role: (json['role'] ?? 'diner').toString(),
    );
  }
}

class MemoryPhoto {
  final int id;
  final int memoryId;
  final String uploaderId;
  final String uploaderName;
  final String imagePath;
  final String caption;
  final int? dishId;
  final DateTime createdAt;

  const MemoryPhoto({
    required this.id,
    required this.memoryId,
    required this.uploaderId,
    this.uploaderName = '朋友',
    required this.imagePath,
    this.caption = '',
    this.dishId,
    required this.createdAt,
  });

  factory MemoryPhoto.fromJson(Map<String, dynamic> json) {
    return MemoryPhoto(
      id: (json['id'] as num).toInt(),
      memoryId: (json['memory_id'] as num?)?.toInt() ?? 0,
      uploaderId: (json['uploader_id'] ?? '').toString(),
      uploaderName: (json['uploader_name'] ?? '朋友').toString(),
      imagePath: (json['image_path'] ?? '').toString(),
      caption: (json['caption'] ?? '').toString(),
      dishId: (json['dish_id'] as num?)?.toInt(),
      createdAt: DateTime.tryParse((json['created_at'] ?? '').toString()) ?? DateTime.now(),
    );
  }
}

class MemoryNote {
  final int id;
  final int memoryId;
  final String authorId;
  final String authorName;
  final String content;
  final DateTime createdAt;

  const MemoryNote({
    required this.id,
    required this.memoryId,
    required this.authorId,
    this.authorName = '朋友',
    required this.content,
    required this.createdAt,
  });

  factory MemoryNote.fromJson(Map<String, dynamic> json) {
    return MemoryNote(
      id: (json['id'] as num).toInt(),
      memoryId: (json['memory_id'] as num?)?.toInt() ?? 0,
      authorId: (json['author_id'] ?? '').toString(),
      authorName: (json['author_name'] ?? '朋友').toString(),
      content: (json['content'] ?? '').toString(),
      createdAt: DateTime.tryParse((json['created_at'] ?? '').toString()) ?? DateTime.now(),
    );
  }
}

class MealMemory {
  final int id;
  final String authorId;
  final String authorName;
  final int? kitchenId;
  final String kitchenName;
  final int? orderId;
  final int? mealEventId;
  final String title;
  final String story;
  final String mood;
  final String memoryDate;
  final String visibility; // private | participants | friends
  final bool isAuthor;
  final bool canContribute;
  final List<MemoryDishItem> dishes;
  final List<MemoryParticipant> participants;
  final List<MemoryPhoto> photos;
  final List<MemoryNote> notes;
  final DateTime createdAt;

  const MealMemory({
    required this.id,
    required this.authorId,
    this.authorName = '我',
    this.kitchenId,
    this.kitchenName = '',
    this.orderId,
    this.mealEventId,
    required this.title,
    this.story = '',
    this.mood = '',
    required this.memoryDate,
    this.visibility = 'private',
    this.isAuthor = true,
    this.canContribute = true,
    this.dishes = const [],
    this.participants = const [],
    this.photos = const [],
    this.notes = const [],
    required this.createdAt,
  });

  String get visibilityLabel {
    switch (visibility) {
      case 'participants':
        return '同桌可见';
      case 'friends':
        return '好友可见';
      default:
        return '仅自己可见';
    }
  }

  factory MealMemory.fromJson(Map<String, dynamic> json) {
    return MealMemory(
      id: (json['id'] as num).toInt(),
      authorId: (json['author_id'] ?? '').toString(),
      authorName: (json['author_name'] ?? '朋友').toString(),
      kitchenId: (json['kitchen_id'] as num?)?.toInt(),
      kitchenName: (json['kitchen_name'] ?? '').toString(),
      orderId: (json['order_id'] as num?)?.toInt(),
      mealEventId: (json['meal_event_id'] as num?)?.toInt(),
      title: (json['title'] ?? '').toString(),
      story: (json['story'] ?? '').toString(),
      mood: (json['mood'] ?? '').toString(),
      memoryDate: (json['memory_date'] ?? '').toString(),
      visibility: (json['visibility'] ?? 'private').toString(),
      isAuthor: json['is_author'] == true,
      canContribute: json['can_contribute'] != false,
      dishes: ((json['dishes'] as List?) ?? const [])
          .whereType<Map>()
          .map((e) => MemoryDishItem.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
      participants: ((json['participants'] as List?) ?? const [])
          .whereType<Map>()
          .map((e) => MemoryParticipant.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
      photos: ((json['photos'] as List?) ?? const [])
          .whereType<Map>()
          .map((e) => MemoryPhoto.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
      notes: ((json['notes'] as List?) ?? const [])
          .whereType<Map>()
          .map((e) => MemoryNote.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
      createdAt: DateTime.tryParse((json['created_at'] ?? '').toString()) ?? DateTime.now(),
    );
  }
}

class MemoryCaptureResult {
  final MealMemory memory;
  final bool alreadyExists;

  const MemoryCaptureResult({required this.memory, this.alreadyExists = false});
}

class MemoryCountRank {
  final int? id;
  final String? userId;
  final String name;
  final int count;

  const MemoryCountRank({this.id, this.userId, required this.name, required this.count});
}

class MemorySummary {
  final String year;
  final String? month;
  final String periodLabel;
  final int totalMeals;
  final int totalPhotos;
  final int totalNotes;
  final int uniqueDishesCount;
  final List<MemoryCountRank> topDishes;
  final List<MemoryCountRank> topCompanions;
  final List<MemoryCountRank> topMoods;
  final List<MemoryCountRank> kitchenBreakdown;
  final List<String> activeDays;

  const MemorySummary({
    required this.year,
    this.month,
    required this.periodLabel,
    this.totalMeals = 0,
    this.totalPhotos = 0,
    this.totalNotes = 0,
    this.uniqueDishesCount = 0,
    this.topDishes = const [],
    this.topCompanions = const [],
    this.topMoods = const [],
    this.kitchenBreakdown = const [],
    this.activeDays = const [],
  });

  factory MemorySummary.fromJson(Map<String, dynamic> json) {
    return MemorySummary(
      year: (json['year'] ?? '').toString(),
      month: json['month']?.toString(),
      periodLabel: (json['period_label'] ?? '').toString(),
      totalMeals: (json['total_meals'] as num?)?.toInt() ?? 0,
      totalPhotos: (json['total_photos'] as num?)?.toInt() ?? 0,
      totalNotes: (json['total_notes'] as num?)?.toInt() ?? 0,
      uniqueDishesCount: (json['unique_dishes_count'] as num?)?.toInt() ?? 0,
      topDishes: ((json['top_dishes'] as List?) ?? const [])
          .whereType<Map>()
          .map((e) => MemoryCountRank(
                id: (e['dish_id'] as num?)?.toInt(),
                name: (e['dish_name'] ?? '').toString(),
                count: (e['count'] as num?)?.toInt() ?? 0,
              ))
          .toList(),
      topCompanions: ((json['top_companions'] as List?) ?? const [])
          .whereType<Map>()
          .map((e) => MemoryCountRank(
                userId: e['user_id']?.toString(),
                name: (e['display_name'] ?? '').toString(),
                count: (e['count'] as num?)?.toInt() ?? 0,
              ))
          .toList(),
      topMoods: ((json['top_moods'] as List?) ?? const [])
          .whereType<Map>()
          .map((e) => MemoryCountRank(
                name: (e['mood'] ?? '').toString(),
                count: (e['count'] as num?)?.toInt() ?? 0,
              ))
          .toList(),
      kitchenBreakdown: ((json['kitchen_breakdown'] as List?) ?? const [])
          .whereType<Map>()
          .map((e) => MemoryCountRank(
                id: (e['kitchen_id'] as num?)?.toInt(),
                name: (e['kitchen_name'] ?? '').toString(),
                count: (e['count'] as num?)?.toInt() ?? 0,
              ))
          .toList(),
      activeDays: ((json['active_days'] as List?) ?? const []).map((e) => e.toString()).toList(),
    );
  }
}

class DishHistoryEntry {
  final int memoryId;
  final String title;
  final String memoryDate;
  final String mood;
  final String story;
  final String dishNote;
  final double? dishRating;
  final List<String> participantNames;
  final List<String> photoPaths;
  final String visibility;

  const DishHistoryEntry({
    required this.memoryId,
    required this.title,
    required this.memoryDate,
    this.mood = '',
    this.story = '',
    this.dishNote = '',
    this.dishRating,
    this.participantNames = const [],
    this.photoPaths = const [],
    this.visibility = 'private',
  });

  factory DishHistoryEntry.fromJson(Map<String, dynamic> json) {
    return DishHistoryEntry(
      memoryId: (json['memory_id'] as num).toInt(),
      title: (json['title'] ?? '').toString(),
      memoryDate: (json['memory_date'] ?? '').toString(),
      mood: (json['mood'] ?? '').toString(),
      story: (json['story'] ?? '').toString(),
      dishNote: (json['dish_note'] ?? '').toString(),
      dishRating: (json['dish_rating'] as num?)?.toDouble(),
      participantNames: ((json['participant_names'] as List?) ?? const []).map((e) => e.toString()).toList(),
      photoPaths: ((json['photo_paths'] as List?) ?? const []).map((e) => e.toString()).toList(),
      visibility: (json['visibility'] ?? 'private').toString(),
    );
  }
}

class DishStoryBundle {
  final int dishId;
  final String dishName;
  final String story;
  final int cookedOrderCount;
  final int memoryCount;
  final double avgRating;
  final int ratingCount;
  final String? lastCookedDate;
  final List<String> photoPaths;
  final List<DishHistoryEntry> history;

  const DishStoryBundle({
    required this.dishId,
    required this.dishName,
    this.story = '',
    this.cookedOrderCount = 0,
    this.memoryCount = 0,
    this.avgRating = 0,
    this.ratingCount = 0,
    this.lastCookedDate,
    this.photoPaths = const [],
    this.history = const [],
  });

  factory DishStoryBundle.fromJson(Map<String, dynamic> json) {
    return DishStoryBundle(
      dishId: (json['dish_id'] as num).toInt(),
      dishName: (json['dish_name'] ?? '').toString(),
      story: (json['story'] ?? '').toString(),
      cookedOrderCount: (json['cooked_order_count'] as num?)?.toInt() ?? 0,
      memoryCount: (json['memory_count'] as num?)?.toInt() ?? 0,
      avgRating: (json['avg_rating'] as num?)?.toDouble() ?? 0,
      ratingCount: (json['rating_count'] as num?)?.toInt() ?? 0,
      lastCookedDate: json['last_cooked_date']?.toString(),
      photoPaths: ((json['photo_paths'] as List?) ?? const []).map((e) => e.toString()).toList(),
      history: ((json['history'] as List?) ?? const [])
          .whereType<Map>()
          .map((e) => DishHistoryEntry.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
    );
  }
}

// ---------- Phase 8: Theme Engine, Entitlements & Privacy-Safe Analytics ----------

class PlusProduct {
  final String productId;
  final String plan;
  final String name;
  final int durationDays;
  final String displayPriceCny;
  final String badge;

  const PlusProduct({
    required this.productId,
    required this.plan,
    required this.name,
    required this.durationDays,
    required this.displayPriceCny,
    this.badge = '',
  });

  factory PlusProduct.fromJson(Map<String, dynamic> json) {
    return PlusProduct(
      productId: (json['product_id'] ?? '').toString(),
      plan: (json['plan'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
      durationDays: (json['duration_days'] as num?)?.toInt() ?? 31,
      displayPriceCny: (json['display_price_cny'] ?? '').toString(),
      badge: (json['badge'] ?? '').toString(),
    );
  }
}

class UserEntitlement {
  final String plan; // free | plus_monthly | plus_yearly
  final bool isPlus;
  final String status; // free | active | expired | revoked
  final String provider;
  final DateTime? expiresAt;
  final int aiDailyQuota;
  final List<String> unlockedThemeIds;

  const UserEntitlement({
    this.plan = 'free',
    this.isPlus = false,
    this.status = 'free',
    this.provider = 'none',
    this.expiresAt,
    this.aiDailyQuota = 50,
    this.unlockedThemeIds = const ['retro_bistro', 'warm_wood', 'olive_garden'],
  });

  bool isThemeUnlocked(String themeId) => unlockedThemeIds.contains(themeId);

  factory UserEntitlement.fromJson(Map<String, dynamic> json) {
    return UserEntitlement(
      plan: (json['plan'] ?? 'free').toString(),
      isPlus: json['is_plus'] == true,
      status: (json['status'] ?? 'free').toString(),
      provider: (json['provider'] ?? 'none').toString(),
      expiresAt: DateTime.tryParse((json['expires_at'] ?? '').toString()),
      aiDailyQuota: (json['ai_daily_quota'] as num?)?.toInt() ?? 50,
      unlockedThemeIds: ((json['unlocked_theme_ids'] as List?) ?? const ['retro_bistro', 'warm_wood', 'olive_garden'])
          .map((e) => e.toString())
          .toList(),
    );
  }
}

class EntitlementBundle {
  final UserEntitlement entitlement;
  final List<PlusProduct> products;
  final bool billingSandboxEnabled;

  const EntitlementBundle({
    this.entitlement = const UserEntitlement(),
    this.products = const [],
    this.billingSandboxEnabled = false,
  });

  factory EntitlementBundle.fromJson(Map<String, dynamic> json) {
    return EntitlementBundle(
      entitlement: json['entitlement'] is Map
          ? UserEntitlement.fromJson(Map<String, dynamic>.from(json['entitlement'] as Map))
          : const UserEntitlement(),
      products: ((json['products'] as List?) ?? const [])
          .whereType<Map>()
          .map((e) => PlusProduct.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
      billingSandboxEnabled: json['billing_sandbox_enabled'] == true,
    );
  }
}

/// Household diner profile supporting both non-app family members (e.g. kids, elders)
/// and persistent dietary / allergen rules linked to kitchen members.
class KitchenHouseholdProfile {
  final int id;
  final int kitchenId;
  final int? memberId;
  final String name;
  final String relationLabel;
  final bool isNonApp;
  final List<String> foodRules;
  final String note;
  final String createdBy;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  const KitchenHouseholdProfile({
    required this.id,
    required this.kitchenId,
    this.memberId,
    required this.name,
    this.relationLabel = '',
    this.isNonApp = true,
    this.foodRules = const [],
    this.note = '',
    this.createdBy = '',
    this.createdAt,
    this.updatedAt,
  });

  String get initial => name.trim().isEmpty ? '家' : name.trim().substring(0, 1);

  String get rulesSummary => foodRules.isEmpty ? '' : foodRules.join(' · ');

  factory KitchenHouseholdProfile.fromJson(Map<String, dynamic> json) {
    final rawRules = json['food_rules'];
    final rules = rawRules is List
        ? rawRules.map((e) => e.toString().trim()).where((e) => e.isNotEmpty).toList()
        : const <String>[];
    return KitchenHouseholdProfile(
      id: (json['id'] as num?)?.toInt() ?? 0,
      kitchenId: (json['kitchen_id'] as num?)?.toInt() ?? 0,
      memberId: (json['member_id'] as num?)?.toInt(),
      name: (json['name'] ?? '').toString(),
      relationLabel: (json['relation_label'] ?? '').toString(),
      isNonApp: json['is_non_app'] != false && json['is_non_app'] != 0,
      foodRules: rules,
      note: (json['note'] ?? '').toString(),
      createdBy: (json['created_by'] ?? '').toString(),
      createdAt: json['created_at'] != null ? DateTime.tryParse(json['created_at'].toString()) : null,
      updatedAt: json['updated_at'] != null ? DateTime.tryParse(json['updated_at'].toString()) : null,
    );
  }
}

String _formatNum(double value) {
  if (value == value.roundToDouble()) {
    return value.toInt().toString();
  }
  return value.toStringAsFixed(1);
}
