import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';
import 'package:shared_preferences/shared_preferences.dart';
import '../config/app_config.dart';
import '../models/models.dart';
import '../utils/availability.dart';
import '../utils/meal_time.dart';
import 'kitchen_backend.dart';

class LocalDemoKitchenBackend implements KitchenBackend {
  static const String _meId = 'demo-user-me';
  static const String _friendMingId = 'demo-user-ming';
  static const String _friendYuId = 'demo-user-yu';

  AppUser _user = const AppUser(
    id: _meId,
    email: 'demo@tablejo.com',
    displayName: '我',
  );

  int _seq = 1000;
  int _nextId() => ++_seq;

  final List<Kitchen> _kitchens = [];
  final Map<int, KitchenInvite> _invites = {};
  final List<KitchenInviteLink> _inviteLinks = [];
  final List<KitchenMember> _members = [];
  final List<Category> _categories = [];
  final List<Dish> _dishes = [];
  final List<Ingredient> _ingredients = [];
  final List<DishIngredient> _recipes = [];
  final List<StockLog> _stockLogs = [];
  final List<KitchenOrder> _orders = [];
  final List<ShortageAlert> _shortages = [];
  final List<AppNotification> _notifications = [];
  final List<DishRating> _ratings = [];
  final List<AiMenuBatch> _aiBatches = [];
  final List<ShoppingListItem> _shoppingItems = [];
  final Map<int, Map<int, double>> _reservationsByOrder = {}; // orderId -> { ingId: amount }
  final List<FriendRecord> _friends = [];
  final List<BlockedUser> _blockedUsers = [];
  final List<DishWish> _wishes = [];
  final List<TreatInvitation> _treatInvitations = [];
  final Map<int, Map<String, Set<String>>> _dishReactions = {}; // dishId -> { kind -> Set<userId> }
  final List<MealEvent> _mealEvents = [];
  final Map<int, List<MealParticipant>> _mealParticipants = {};
  final Map<int, List<MealCandidateDish>> _mealCandidates = {};
  final Map<int, Map<int, Set<String>>> _mealVotes = {}; // eventId -> { candId -> Set<userId> }
  final Map<int, List<MealMenuItem>> _mealMenuItems = {};
  final Map<int, List<MealTask>> _mealTasks = {};
  final List<MealMemory> _memories = [];
  final List<KitchenHouseholdProfile> _householdProfiles = [];
  UserEntitlement _entitlement = const UserEntitlement();
  final Map<String, int> _analyticsFunnel = {};
  int _aiUsedToday = 0;

  static const Set<String> _kPlusThemeIds = {
    'healing_journal',
    'midnight_izakaya',
    'french_patisserie',
  };
  static const List<PlusProduct> _kDemoProducts = [
    PlusProduct(
      productId: 'tablejo_plus_monthly',
      plan: 'plus_monthly',
      name: 'Tablejo Plus 月度会员',
      durationDays: 31,
      displayPriceCny: '¥12 / 月',
      badge: '灵活体验',
    ),
    PlusProduct(
      productId: 'tablejo_plus_yearly',
      plan: 'plus_yearly',
      name: 'Tablejo Plus 年度会员',
      durationDays: 366,
      displayPriceCny: '¥98 / 年',
      badge: '省 32%',
    ),
  ];
  final Map<String, Uint8List> _uploadedImages = {};
  final Map<String, String> _uploadedDataUris = {};
  bool _coversLoaded = false;
  void Function()? _onChanged;

  static const _kDemoCoversKey = 'tablejo_demo_kitchen_covers_v1';

  LocalDemoKitchenBackend() {
    _seed();
  }

  Future<void> _ensurePersistedCoversLoaded() async {
    if (_coversLoaded) return;
    _coversLoaded = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_kDemoCoversKey);
      if (raw == null || raw.isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return;
      for (final entry in decoded.entries) {
        final kId = int.tryParse(entry.key.toString());
        final dataUri = entry.value?.toString();
        if (kId == null || dataUri == null || dataUri.isEmpty) continue;
        final path = 'demo-cover://persisted-$kId';
        _uploadedDataUris[path] = dataUri;
        final idx = _kitchens.indexWhere((k) => k.id == kId);
        if (idx >= 0) {
          _kitchens[idx] = _kitchens[idx].copyWith(coverPath: path);
        }
      }
    } catch (_) {
      // Safe fallback in headless unit tests without SharedPreferences binding.
    }
  }

  Future<void> _persistKitchenCover(int kitchenId, String? coverPath) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_kDemoCoversKey);
      final map = raw != null && raw.isNotEmpty
          ? Map<String, dynamic>.from(jsonDecode(raw) as Map)
          : <String, dynamic>{};
      if (coverPath == null || coverPath.isEmpty) {
        map.remove('$kitchenId');
      } else {
        final uri = _uploadedDataUris[coverPath] ?? (coverPath.startsWith('data:image/') ? coverPath : null);
        if (uri != null) {
          map['$kitchenId'] = uri;
        }
      }
      await prefs.setString(_kDemoCoversKey, jsonEncode(map));
    } catch (_) {
      // Ignore in headless unit tests.
    }
  }

  void _notify() => _onChanged?.call();

  void _seed() {
    final now = DateTime.now();

    _householdProfiles.add(
      KitchenHouseholdProfile(
        id: 7001,
        kitchenId: 1,
        name: '奶奶',
        relationLabel: '长辈',
        isNonApp: true,
        foodRules: const ['不吃辣', '少盐少油'],
        note: '炖菜软烂一点',
        createdBy: _meId,
        createdAt: now.subtract(const Duration(days: 5)),
        updatedAt: now.subtract(const Duration(days: 5)),
      ),
    );

    // 1. My own kitchen
    _kitchens.addAll([
      Kitchen(
        id: 1,
        ownerId: _meId,
        name: '我的私房小厨',
        description: '家常菜，来吃饭前提前点一下',
        themeId: 'retro_bistro',
        story: '不赚钱的小餐馆，只招待喜欢的人。周末慢火炖肉，工作日快手小炒。',
        chefBio: '爱做家常炖菜的周末主厨',
        openStatus: 'open',
        bookingHours: '工作日 19:00 后 · 周末全天',
        isPublic: false,
        createdAt: now.subtract(const Duration(days: 14)),
      ),
      Kitchen(
        id: 2,
        ownerId: _friendMingId,
        name: '阿明的小灶',
        description: '川湘家常菜和下酒小菜',
        themeId: 'warm_wood',
        story: '一锅热油，两盘下饭小炒，三五好友小酌正好。',
        chefBio: '阿明 · 嗜辣星人',
        openStatus: 'open',
        bookingHours: '周五至周日晚间',
        isPublic: false,
        createdAt: now.subtract(const Duration(days: 9)),
      ),
      Kitchen(
        id: 3,
        ownerId: _friendYuId,
        name: '小雨家周末饭局',
        description: '煲汤和面食为主，周末做饭',
        themeId: 'olive_garden',
        story: '慢炖三小时的一锅好汤，留给愿意慢慢吃饭的人。',
        chefBio: '小雨 · 广东靓汤爱好者',
        openStatus: 'reservation',
        bookingHours: '需提前一天预约',
        isPublic: false,
        createdAt: now.subtract(const Duration(days: 5)),
      ),
    ]);

    _invites[1] = KitchenInvite(
      kitchenId: 1,
      inviteCode: 'HOME8888',
      createdAt: now.subtract(const Duration(days: 14)),
    );
    _invites[2] = KitchenInvite(
      kitchenId: 2,
      inviteCode: 'MING2026',
      createdAt: now.subtract(const Duration(days: 9)),
    );
    _invites[3] = KitchenInvite(
      kitchenId: 3,
      inviteCode: 'RAIN6666',
      createdAt: now.subtract(const Duration(days: 5)),
    );

    _inviteLinks.addAll([
      KitchenInviteLink(
        id: 501,
        kitchenId: 1,
        code: 'HOME8888',
        role: 'guest',
        scope: 'h5_order',
        label: '亲友点菜邀请',
        createdAt: now.subtract(const Duration(days: 14)),
        shareUrl: 'https://tablejo.com/invite/HOME8888',
      ),
      KitchenInviteLink(
        id: 502,
        kitchenId: 2,
        code: 'MING2026',
        role: 'guest',
        scope: 'h5_order',
        label: '亲友点菜邀请',
        createdAt: now.subtract(const Duration(days: 9)),
        shareUrl: 'https://tablejo.com/invite/MING2026',
      ),
      KitchenInviteLink(
        id: 503,
        kitchenId: 3,
        code: 'RAIN6666',
        role: 'guest',
        scope: 'h5_order',
        label: '亲友点菜邀请',
        createdAt: now.subtract(const Duration(days: 5)),
        shareUrl: 'https://tablejo.com/invite/RAIN6666',
      ),
    ]);

    _members.addAll([
      KitchenMember(
        id: 1,
        kitchenId: 1,
        userId: _meId,
        role: 'owner',
        nickname: '我',
        createdAt: now.subtract(const Duration(days: 14)),
      ),
      KitchenMember(
        id: 2,
        kitchenId: 1,
        userId: _friendYuId,
        role: 'chef',
        nickname: '小雨',
        createdAt: now.subtract(const Duration(days: 7)),
      ),
      KitchenMember(
        id: 3,
        kitchenId: 2,
        userId: _friendMingId,
        role: 'owner',
        nickname: '阿明',
        createdAt: now.subtract(const Duration(days: 9)),
      ),
      KitchenMember(
        id: 4,
        kitchenId: 3,
        userId: _friendYuId,
        role: 'owner',
        nickname: '小雨',
        createdAt: now.subtract(const Duration(days: 5)),
      ),
      // In friends-only v1 mode, user already joined two friends' kitchens as guest diner
      KitchenMember(
        id: 5,
        kitchenId: 2,
        userId: _meId,
        role: 'guest',
        nickname: '我',
        createdAt: now.subtract(const Duration(days: 4)),
      ),
      KitchenMember(
        id: 6,
        kitchenId: 3,
        userId: _meId,
        role: 'guest',
        nickname: '我',
        createdAt: now.subtract(const Duration(days: 3)),
      ),
    ]);

    _categories.addAll([
      const Category(id: 10, kitchenId: 1, name: '招牌硬菜', sortOrder: 1),
      const Category(id: 11, kitchenId: 1, name: '快手小炒', sortOrder: 2),
      const Category(id: 12, kitchenId: 1, name: '暖胃靓汤', sortOrder: 3),
      const Category(id: 20, kitchenId: 2, name: '麻辣下饭', sortOrder: 1),
      const Category(id: 21, kitchenId: 2, name: '凉拌下酒', sortOrder: 2),
      const Category(id: 30, kitchenId: 3, name: '慢炖暖汤', sortOrder: 1),
      const Category(id: 31, kitchenId: 3, name: '手作主食', sortOrder: 2),
    ]);

    _ingredients.addAll([
      const Ingredient(id: 100, kitchenId: 1, name: '猪肋排', unit: '克', stock: 800, alertThreshold: 400, sortOrder: 1),
      Ingredient(
        id: 101,
        kitchenId: 1,
        name: '番茄',
        unit: '个',
        stock: 6,
        alertThreshold: 2,
        expiresAt: now.add(const Duration(days: 1)),
        sortOrder: 2,
      ),
      Ingredient(
        id: 102,
        kitchenId: 1,
        name: '鸡蛋',
        unit: '个',
        stock: 12,
        alertThreshold: 4,
        expiresAt: now.add(const Duration(days: 10)),
        sortOrder: 3,
      ),
      Ingredient(
        id: 103,
        kitchenId: 1,
        name: '嫩豆腐',
        unit: '盒',
        stock: 1,
        alertThreshold: 2,
        expiresAt: now.subtract(const Duration(days: 1)),
        sortOrder: 4,
      ),
      const Ingredient(id: 104, kitchenId: 1, name: '鲜虾', unit: '克', stock: 0, alertThreshold: 200, sortOrder: 5),
      const Ingredient(id: 200, kitchenId: 2, name: '牛里脊', unit: '克', stock: 600, alertThreshold: 250, sortOrder: 1),
      Ingredient(
        id: 201,
        kitchenId: 2,
        name: '鸡腿肉',
        unit: '克',
        stock: 900,
        alertThreshold: 300,
        expiresAt: now.add(const Duration(days: 2)),
        sortOrder: 2,
      ),
    ]);

    final oldDishTime = now.subtract(const Duration(days: 12));
    _dishes.addAll([
      Dish(
        id: 101,
        kitchenId: 1,
        categoryId: 10,
        name: '秘制红烧排骨',
        description: '偏甜口，炖得比较烂',
        recipe: '1. 肋排冷水下锅焯水，加姜片料酒去腥。\n2. 冰糖小火炒糖色，下排骨翻炒上色。\n3. 加生抽、老抽、八角桂皮与热水没过排骨，小火焖 45 分钟大火收汁。',
        tags: const ['硬菜', '下饭', '不辣'],
        isSignature: true,
        sortOrder: 1,
        createdAt: oldDishTime,
      ),
      Dish(
        id: 102,
        kitchenId: 1,
        categoryId: 11,
        name: '番茄炒蛋',
        description: '微甜，带汤汁',
        recipe: '1. 鸡蛋加少许盐打散，滑炒至蓬松盛出。\n2. 番茄去皮切块炒出沙，加半勺白糖提鲜。\n3. 倒回鸡蛋翻匀撒葱花出锅。',
        tags: const ['快手', '不辣', '家常'],
        isSignature: true,
        sortOrder: 2,
        createdAt: oldDishTime,
      ),
      Dish(
        id: 103,
        kitchenId: 1,
        categoryId: 11,
        name: '蒜蓉粉丝蒸虾',
        description: '蒜蓉粉丝打底，目前家里缺鲜虾',
        recipe: '1. 鲜虾开背去虾线，粉丝温水泡软铺盘底。\n2. 铺上炒香的金银蒜蓉酱，大火蒸 6 分钟。\n3. 淋蒸鱼豉油，泼热油激香。',
        tags: const ['海鲜', '宴客', '不辣'],
        sortOrder: 3,
        createdAt: oldDishTime,
      ),
      Dish(
        id: 104,
        kitchenId: 1,
        categoryId: 12,
        name: '虾皮紫菜豆腐汤',
        description: '清淡快手汤',
        recipe: '1. 嫩豆腐切小块，水开下豆腐与虾皮煮 3 分钟。\n2. 放入紫菜、少许盐和白胡椒粉，淋几滴香油。',
        tags: const ['清淡', '汤羹', '快手'],
        sortOrder: 4,
        createdAt: oldDishTime,
      ),
      Dish(
        id: 201,
        kitchenId: 2,
        categoryId: 20,
        name: '水煮牛肉',
        description: '麻辣口，配豆芽和油麦菜',
        recipe: '牛里脊逆纹切片上浆，豆瓣酱炒香煮底菜，滑入牛肉片后泼热油激香蒜末干辣椒。',
        tags: const ['川菜', '微辣', '下饭'],
        sortOrder: 1,
        createdAt: oldDishTime,
      ),
      Dish(
        id: 202,
        kitchenId: 2,
        categoryId: 20,
        name: '歌乐山辣子鸡',
        description: '干香微辣',
        recipe: '鸡腿肉切丁腌制复炸至酥脆，干辣椒花椒小火煸香后下鸡丁翻炒撒白芝麻。',
        tags: const ['川菜', '重辣', '下酒'],
        sortOrder: 2,
        createdAt: now.subtract(const Duration(minutes: 15)),
        updatedAt: now.subtract(const Duration(minutes: 15)),
      ),
      Dish(
        id: 203,
        kitchenId: 2,
        categoryId: 21,
        name: '拍黄瓜拌木耳',
        description: '酸辣凉拌菜',
        recipe: '黄瓜拍裂切段，焯水木耳沥干，加蒜末、陈醋、生抽、辣椒油拌匀。',
        tags: const ['凉菜', '快手', '爽口'],
        sortOrder: 3,
        createdAt: oldDishTime,
      ),
      Dish(
        id: 301,
        kitchenId: 3,
        categoryId: 30,
        name: '莲藕排骨老火汤',
        description: '粉藕排骨慢炖两小时',
        recipe: '洪湖粉藕滚刀切块，与焯水排骨、姜片慢炖 2 小时，出锅前加盐调味。',
        tags: const ['汤羹', '清淡', '滋补'],
        sortOrder: 1,
        createdAt: oldDishTime,
      ),
      Dish(
        id: 302,
        kitchenId: 3,
        categoryId: 31,
        name: '葱油拌面',
        description: '熬葱油拌手擀面',
        recipe: '小葱切段小火熬至焦黄，加生抽老抽白糖调汁，浇在煮好的手擀面上。',
        tags: const ['主食', '快手', '不辣'],
        sortOrder: 2,
        createdAt: now.subtract(const Duration(minutes: 25)),
        updatedAt: now.subtract(const Duration(minutes: 25)),
      ),
    ]);

    _recipes.addAll([
      const DishIngredient(id: 1, kitchenId: 1, dishId: 101, ingredientId: 100, amount: 350),
      const DishIngredient(id: 2, kitchenId: 1, dishId: 102, ingredientId: 101, amount: 2),
      const DishIngredient(id: 3, kitchenId: 1, dishId: 102, ingredientId: 102, amount: 3),
      const DishIngredient(id: 4, kitchenId: 1, dishId: 103, ingredientId: 104, amount: 250),
      const DishIngredient(id: 5, kitchenId: 1, dishId: 104, ingredientId: 103, amount: 1),
      const DishIngredient(id: 6, kitchenId: 2, dishId: 201, ingredientId: 200, amount: 250),
      const DishIngredient(id: 7, kitchenId: 2, dishId: 202, ingredientId: 201, amount: 300),
    ]);

    _stockLogs.addAll([
      StockLog(
        id: 1,
        ingredientId: 100,
        mode: 'delta',
        change: 800,
        balance: 800,
        reason: '周末逛菜市场采购',
        createdAt: now.subtract(const Duration(hours: 6)),
      ),
      StockLog(
        id: 2,
        ingredientId: 101,
        mode: 'delta',
        change: 6,
        balance: 6,
        reason: '买菜添置',
        createdAt: now.subtract(const Duration(hours: 5)),
      ),
    ]);

    final today = todayDateString(now);

    // Sample received order for my kitchen (from friend 阿明)
    _orders.add(
      KitchenOrder(
        id: 501,
        kitchenId: 1,
        ownerId: _meId,
        dinerId: _friendMingId,
        dinerName: '阿明',
        status: 'pending',
        note: '排骨少放点糖，多焖点米饭',
        orderDate: today,
        mealTimeType: 'point',
        mealTimeStart: '18:30',
        createdAt: now.subtract(const Duration(minutes: 12)),
        kitchenName: '我的私房小厨',
        items: const [
          OrderItem(id: 1, orderId: 501, dishId: 101, dishName: '秘制红烧排骨', quantity: 1),
          OrderItem(id: 2, orderId: 501, dishId: 102, dishName: '番茄炒蛋', quantity: 1),
        ],
      ),
    );

    // Sample order I placed at 阿明的小灶
    _orders.add(
      KitchenOrder(
        id: 502,
        kitchenId: 2,
        ownerId: _friendMingId,
        dinerId: _meId,
        dinerName: '我',
        status: 'accepted',
        note: '微辣就好，谢谢明哥',
        orderDate: today,
        mealTimeType: 'range',
        mealTimeStart: '19:00',
        mealTimeEnd: '19:30',
        ackedAt: now.subtract(const Duration(minutes: 20)),
        decidedAt: now.subtract(const Duration(minutes: 15)),
        createdAt: now.subtract(const Duration(minutes: 25)),
        kitchenName: '阿明的小灶',
        items: const [
          OrderItem(id: 3, orderId: 502, dishId: 201, dishName: '水煮牛肉', quantity: 1),
          OrderItem(id: 4, orderId: 502, dishId: 203, dishName: '拍黄瓜拌木耳', quantity: 1),
        ],
      ),
    );

    // Completed sample order I placed yesterday so user can try rating right away
    final yesterday = todayDateString(now.subtract(const Duration(days: 1)));
    _orders.add(
      KitchenOrder(
        id: 503,
        kitchenId: 3,
        ownerId: _friendYuId,
        dinerId: _meId,
        dinerName: '我',
        status: 'done',
        note: '汤多盛一碗',
        orderDate: yesterday,
        mealTimeType: 'point',
        mealTimeStart: '18:30',
        ackedAt: now.subtract(const Duration(days: 1, hours: 2)),
        decidedAt: now.subtract(const Duration(days: 1, hours: 1, minutes: 50)),
        doneAt: now.subtract(const Duration(days: 1, hours: 1)),
        createdAt: now.subtract(const Duration(days: 1, hours: 2, minutes: 10)),
        kitchenName: '小雨家周末饭局',
        items: const [
          OrderItem(id: 5, orderId: 503, dishId: 301, dishName: '莲藕排骨老火汤', quantity: 1),
          OrderItem(id: 6, orderId: 503, dishId: 302, dishName: '葱油拌面', quantity: 1),
        ],
      ),
    );

    _ratings.addAll([
      DishRating(
        id: 901,
        kitchenId: 1,
        dishId: 101,
        userId: _friendMingId,
        raterName: '阿明',
        score: 5,
        comment: '炖得很烂，甜度刚好',
        createdAt: now.subtract(const Duration(days: 3)),
      ),
      DishRating(
        id: 902,
        kitchenId: 1,
        dishId: 101,
        userId: _friendYuId,
        raterName: '小雨',
        score: 5,
        comment: '配米饭很下饭',
        createdAt: now.subtract(const Duration(days: 2)),
      ),
      DishRating(
        id: 903,
        kitchenId: 1,
        dishId: 102,
        userId: _friendMingId,
        raterName: '阿明',
        score: 4,
        comment: '鸡蛋挺嫩',
        createdAt: now.subtract(const Duration(days: 2)),
      ),
      DishRating(
        id: 904,
        kitchenId: 2,
        dishId: 201,
        userId: _meId,
        raterName: '我',
        score: 5,
        comment: '牛肉不老，麻味够',
        createdAt: now.subtract(const Duration(days: 4)),
      ),
      DishRating(
        id: 905,
        kitchenId: 2,
        dishId: 203,
        userId: _friendYuId,
        raterName: '小雨',
        score: 4,
        comment: '清爽解腻',
        createdAt: now.subtract(const Duration(days: 3)),
      ),
      DishRating(
        id: 906,
        kitchenId: 3,
        dishId: 301,
        userId: _friendMingId,
        raterName: '阿明',
        score: 5,
        comment: '莲藕很粉',
        createdAt: now.subtract(const Duration(days: 1)),
      ),
    ]);

    // Phase 5 Demo Seed: independent friends, wishes, treat invitations & dish reactions
    _friends.addAll([
      FriendRecord(
        id: 701,
        friendUserId: _friendMingId,
        displayName: '阿明',
        friendCode: 'TKMING88',
        status: 'accepted',
        createdAt: now.subtract(const Duration(days: 8)),
      ),
      FriendRecord(
        id: 702,
        friendUserId: _friendYuId,
        displayName: '小雨',
        friendCode: 'TKRAIN66',
        status: 'accepted',
        createdAt: now.subtract(const Duration(days: 5)),
      ),
    ]);

    _wishes.addAll([
      DishWish(
        id: 801,
        kitchenId: 1,
        kitchenName: '我的私房小厨',
        requesterId: _friendYuId,
        requesterName: '小雨',
        dishName: '手打虾滑玉米汤',
        note: '降温了，好想喝一碗热乎的鲜汤',
        preferredDate: todayDateString(now.add(const Duration(days: 2))),
        status: 'pending',
        createdAt: now.subtract(const Duration(hours: 4)),
      ),
    ]);

    _treatInvitations.addAll([
      TreatInvitation(
        id: 851,
        kitchenId: 2,
        kitchenName: '阿明的小灶',
        hostId: _friendMingId,
        hostName: '阿明',
        inviteeId: _meId,
        inviteeName: '我',
        code: 'INV8821A',
        title: '周六晚上来我家吃水煮牛肉！',
        message: '刚买到超嫩牛里脊，带好胃口过来就行～',
        mealDate: todayDateString(now.add(const Duration(days: 2))),
        mealTime: '19:00',
        recommendedDishIds: const [201, 203],
        recommendedDishNames: const ['水煮牛肉', '凉拌木耳'],
        status: 'sent',
        createdAt: now.subtract(const Duration(hours: 2)),
      ),
    ]);

    _dishReactions[201] = {
      'like': {_friendYuId},
      'favorite': {_meId},
      'yummy': {_friendYuId, _meId},
      'want': <String>{},
    };
    _dishReactions[101] = {
      'like': {_friendMingId, _friendYuId},
      'favorite': {_friendMingId},
      'yummy': {_friendYuId},
      'want': {_friendMingId},
    };

    // Phase 6 Demo Seed: collaborative weekend group dinner
    _mealEvents.add(
      MealEvent(
        id: 951,
        kitchenId: 1,
        kitchenName: '我的私房小厨',
        hostId: _meId,
        hostName: '我',
        code: 'EVT2026A',
        title: '周末好友围炉小聚',
        description: '大家一起投票选 4 道菜，欢迎带点水果和饮料～',
        eventDate: todayDateString(now.add(const Duration(days: 3))),
        eventTime: '18:30',
        locationNote: '我家客厅餐桌',
        status: 'voting',
        participantCount: 3,
        createdAt: now.subtract(const Duration(hours: 5)),
      ),
    );
    _mealParticipants[951] = [
      const MealParticipant(id: 1, eventId: 951, userId: _meId, displayName: '我', role: 'host', rsvpStatus: 'going'),
      const MealParticipant(id: 2, eventId: 951, userId: _friendMingId, displayName: '阿明', role: 'guest', rsvpStatus: 'going'),
      const MealParticipant(id: 3, eventId: 951, userId: _friendYuId, displayName: '小雨', role: 'guest', rsvpStatus: 'going', dietaryNote: '少放香菜'),
    ];
    _mealCandidates[951] = [
      const MealCandidateDish(
        id: 961,
        eventId: 951,
        dishId: 101,
        dishName: '红烧排骨',
        suggestedBy: _meId,
        suggestedByName: '我',
        note: '招牌必点',
        voteCount: 2,
        myVoted: true,
      ),
      const MealCandidateDish(
        id: 962,
        eventId: 951,
        dishId: 102,
        dishName: '番茄炒蛋',
        suggestedBy: _friendYuId,
        suggestedByName: '小雨',
        note: '清爽下饭',
        voteCount: 1,
        myVoted: false,
      ),
    ];
    _mealVotes[951] = {
      961: {_meId, _friendMingId},
      962: {_friendYuId},
    };
    _mealTasks[951] = [
      const MealTask(
        id: 971,
        eventId: 951,
        kind: 'bring_drink',
        title: '带两瓶无醇起泡酒和草莓',
        assigneeId: _friendMingId,
        assigneeName: '阿明',
        status: 'claimed',
        createdBy: _meId,
      ),
      const MealTask(
        id: 972,
        eventId: 951,
        kind: 'bring_dish',
        title: '带一盘凉拌小菜或甜品',
        status: 'open',
        createdBy: _meId,
      ),
    ];

    // Phase 7: Seed demo food memories (default private + one shared with participants)
    final memDate1 = todayDateString(now.subtract(const Duration(days: 2)));
    final memDate2 = todayDateString(now.subtract(const Duration(days: 6)));
    _memories.addAll([
      MealMemory(
        id: 1001,
        authorId: _meId,
        authorName: '我',
        kitchenId: 1,
        kitchenName: '我的私房小厨',
        title: '雨夜的一锅红烧排骨',
        story: '下班路上下起了小雨，回家慢火炖了 50 分钟排骨，满屋子都是焦糖冰糖香。和阿明边吃边聊到十点半。',
        mood: '暖胃',
        memoryDate: memDate1,
        visibility: 'participants',
        isAuthor: true,
        canContribute: true,
        dishes: const [
          MemoryDishItem(id: 1011, memoryId: 1001, dishId: 101, dishName: '秘制红烧排骨', rating: 5, note: '收汁刚刚好，骨肉分离'),
          MemoryDishItem(id: 1012, memoryId: 1001, dishId: 102, dishName: '番茄炒蛋', rating: 4.5, note: '加了一点点番茄酱更浓郁'),
        ],
        participants: const [
          MemoryParticipant(id: 1021, memoryId: 1001, userId: _meId, displayName: '我', role: 'host'),
          MemoryParticipant(id: 1022, memoryId: 1001, userId: _friendMingId, displayName: '阿明', role: 'diner'),
        ],
        notes: [
          MemoryNote(
            id: 1031,
            memoryId: 1001,
            authorId: _friendMingId,
            authorName: '阿明',
            content: '今天这锅排骨封神了！连汤汁都拌了两碗饭～',
            createdAt: now.subtract(const Duration(days: 2)),
          ),
        ],
        createdAt: now.subtract(const Duration(days: 2)),
      ),
      MealMemory(
        id: 1002,
        authorId: _meId,
        authorName: '我',
        kitchenId: 1,
        kitchenName: '我的私房小厨',
        title: '一个人的周日早午餐',
        story: '慢慢试了新买的手冲豆，配一盘热腾腾的番茄炒蛋，安静又治愈。',
        mood: '家常',
        memoryDate: memDate2,
        visibility: 'private',
        isAuthor: true,
        canContribute: true,
        dishes: const [
          MemoryDishItem(id: 1013, memoryId: 1002, dishId: 102, dishName: '番茄炒蛋', rating: 5),
        ],
        participants: const [
          MemoryParticipant(id: 1023, memoryId: 1002, userId: _meId, displayName: '我', role: 'host'),
        ],
        createdAt: now.subtract(const Duration(days: 6)),
      ),
    ]);

    // Seed chef story on signature dish 101
    final d101Idx = _dishes.indexWhere((d) => d.id == 101);
    if (d101Idx >= 0) {
      _dishes[d101Idx] = _dishes[d101Idx].copyWith(
        story: '家里最受欢迎的一道硬菜：小火把冰糖炒出琥珀色糖色，再加半罐啤酒慢炖，汤汁拌米饭最绝。',
      );
    }

    _notifications.add(
      AppNotification(
        id: 701,
        kitchenId: 1,
        orderId: 501,
        title: '阿明 刚点了菜',
        body: '秘制红烧排骨、番茄炒蛋 · 想吃 18:30',
        createdAt: now.subtract(const Duration(minutes: 12)),
      ),
    );
  }

  @override
  String get backendName => '本地体验模式';

  @override
  bool get isCloud => false;

  @override
  AppUser? get currentUser => _user;

  @override
  Future<AppUser?> restoreSession() async => _user;

  @override
  Future<AppUser> signInWithPassword(String email, String password) async {
    _user = AppUser(id: _meId, email: email, displayName: email.split('@').first);
    return _user;
  }

  @override
  Future<void> sendSignupVerificationCode(String email) async {}

  @override
  Future<AppUser> signUpWithPassword(
    String email,
    String password, {
    String? displayName,
    String? verificationCode,
  }) async {
    _user = AppUser(
      id: _meId,
      email: email,
      displayName: (displayName ?? '').trim().isNotEmpty ? displayName!.trim() : email.split('@').first,
    );
    return _user;
  }

  @override
  Future<AppUser> signInWithApple({
    required String identityToken,
    String? displayName,
    String? email,
  }) async {
    _user = AppUser(
      id: _meId,
      email: (email ?? '').trim().isNotEmpty ? email!.trim() : 'apple@tablejo.com',
      displayName: (displayName ?? '').trim().isNotEmpty ? displayName!.trim() : '我',
    );
    return _user;
  }

  @override
  Future<AppUser> signInWithGoogle({
    required String idToken,
    String? displayName,
    String? email,
  }) async {
    _user = AppUser(
      id: _meId,
      email: (email ?? '').trim().isNotEmpty ? email!.trim() : 'google@tablejo.com',
      displayName: (displayName ?? '').trim().isNotEmpty ? displayName!.trim() : '我',
    );
    return _user;
  }

  @override
  Future<void> signOut() async {}

  @override
  Future<void> deleteAccount() async {
    _kitchens.removeWhere((k) => k.ownerId == _user.id);
    _members.removeWhere((m) => m.userId == _user.id);
    _orders.removeWhere((o) => o.dinerId == _user.id || o.ownerId == _user.id);
    _ratings.removeWhere((r) => r.userId == _user.id);
    _notifications.clear();
    _notify();
  }

  @override
  void subscribeLiveUpdates(void Function() onChanged) {
    _onChanged = onChanged;
  }

  @override
  void unsubscribeLiveUpdates() {
    _onChanged = null;
  }

  @override
  Future<List<Kitchen>> fetchMyKitchens() async {
    await _ensurePersistedCoversLoaded();
    final myRows = _members.where((m) => m.userId == _user.id).toList();
    final result = <Kitchen>[];
    for (final m in myRows) {
      final k = _kitchens.where((e) => e.id == m.kitchenId).firstOrNull;
      if (k != null) {
        result.add(
          k.copyWith(
            memberId: m.id,
            role: m.role,
            myNickname: m.nickname,
            isOwner: m.role == 'owner' || k.ownerId == _user.id,
          ),
        );
      }
    }
    return result;
  }

  @override
  Future<Kitchen?> fetchKitchen(int kitchenId) async {
    await _ensurePersistedCoversLoaded();
    final k = _kitchens.where((e) => e.id == kitchenId).firstOrNull;
    if (k == null) return null;
    final m = _members.where((e) => e.kitchenId == kitchenId && e.userId == _user.id).firstOrNull;
    return k.copyWith(
      memberId: m?.id,
      role: m?.role,
      myNickname: m?.nickname,
      isOwner: m?.role == 'owner' || k.ownerId == _user.id,
    );
  }

  @override
  Future<List<Kitchen>> searchKitchens({String keyword = ''}) async {
    await _ensurePersistedCoversLoaded();
    final kw = keyword.trim().toLowerCase();
    final myKitchenIds = _members.where((m) => m.userId == _user.id).map((m) => m.kitchenId).toSet();
    return _kitchens.where((k) {
      final isMember = myKitchenIds.contains(k.id);
      final visible = AppConfig.enablePublicKitchens ? (k.isPublic || isMember) : isMember;
      if (!visible) return false;
      if (kw.isEmpty) return AppConfig.enablePublicKitchens ? k.isPublic : isMember;
      return k.name.toLowerCase().contains(kw) || k.description.toLowerCase().contains(kw);
    }).toList();
  }

  @override
  Future<Map<int, int>> countPublicDishes(List<int> kitchenIds) async {
    final result = {for (final id in kitchenIds) id: 0};
    for (final d in _dishes) {
      if (result.containsKey(d.kitchenId) && d.isPublic && d.isAvailable) {
        result[d.kitchenId] = (result[d.kitchenId] ?? 0) + 1;
      }
    }
    return result;
  }

  @override
  Future<Kitchen> createKitchen({
    required String name,
    String description = '',
    String? coverPath,
    String? avatarPath,
    String themeId = 'retro_bistro',
    String story = '',
    String chefBio = '',
    String openStatus = 'open',
    String bookingHours = '',
    String menuStyle = 'list',
    String? inventoryMode,
    bool isPublic = false,
    bool linkIngredients = true,
    String nickname = '',
  }) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) throw Exception('kitchen_name_required');
    if (_kPlusThemeIds.contains(themeId) && !_entitlement.isPlus) {
      throw Exception('entitlement_required');
    }
    final id = _nextId();
    final now = DateTime.now();
    final cleanCover = (coverPath != null && coverPath.isNotEmpty) ? coverPath : null;
    final resolvedMode = inventoryMode ?? (linkIngredients ? 'exact' : 'light');
    final kitchen = Kitchen(
      id: id,
      ownerId: _user.id,
      name: trimmed,
      description: description.trim(),
      coverPath: cleanCover,
      avatarPath: (avatarPath != null && avatarPath.isNotEmpty) ? avatarPath : null,
      themeId: themeId,
      story: story.trim(),
      chefBio: chefBio.trim(),
      openStatus: openStatus,
      bookingHours: bookingHours.trim(),
      menuStyle: menuStyle,
      inventoryMode: resolvedMode,
      isPublic: isPublic,
      linkIngredients: resolvedMode != 'light',
      createdAt: now,
      role: 'owner',
      myNickname: nickname.trim().isEmpty ? '主厨' : nickname.trim(),
      isOwner: true,
    );
    _kitchens.insert(0, kitchen);
    final memberId = _nextId();
    _members.add(
      KitchenMember(
        id: memberId,
        kitchenId: id,
        userId: _user.id,
        role: 'owner',
        nickname: kitchen.myNickname ?? '主厨',
        createdAt: now,
      ),
    );
    final code = _randomCode();
    _invites[id] = KitchenInvite(
      kitchenId: id,
      inviteCode: code,
      createdAt: now,
    );
    _inviteLinks.add(
      KitchenInviteLink(
        id: _nextId(),
        kitchenId: id,
        code: code,
        role: 'guest',
        scope: 'h5_order',
        label: '亲友点菜邀请',
        createdAt: now,
        isActive: true,
        shareUrl: 'https://tablejo.com/invite/$code',
      ),
    );
    if (cleanCover != null) {
      await _persistKitchenCover(id, cleanCover);
    }
    _notify();
    return kitchen.copyWith(memberId: memberId);
  }

  @override
  Future<Kitchen> updateKitchen(
    int kitchenId, {
    required String name,
    required String description,
    required bool isPublic,
    bool? linkIngredients,
    String? inventoryMode,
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
  }) async {
    final idx = _kitchens.indexWhere((k) => k.id == kitchenId);
    if (idx < 0) throw Exception('kitchen_not_found');
    if (themeId != null &&
        themeId != _kitchens[idx].themeId &&
        _kPlusThemeIds.contains(themeId) &&
        !_entitlement.isPlus) {
      throw Exception('entitlement_required');
    }
    final updated = _kitchens[idx].copyWith(
      name: name.trim(),
      description: description.trim(),
      isPublic: isPublic,
      linkIngredients: linkIngredients,
      inventoryMode: inventoryMode,
      coverPath: coverPath,
      clearCover: clearCover,
      avatarPath: avatarPath,
      clearAvatar: clearAvatar,
      themeId: themeId,
      story: story?.trim(),
      chefBio: chefBio?.trim(),
      openStatus: openStatus,
      bookingHours: bookingHours?.trim(),
      menuStyle: menuStyle,
    );
    _kitchens[idx] = updated;
    if (clearCover || coverPath != null) {
      await _persistKitchenCover(kitchenId, updated.coverPath);
    }
    _notify();
    final m = _members.where((e) => e.kitchenId == kitchenId && e.userId == _user.id).firstOrNull;
    return updated.copyWith(
      memberId: m?.id,
      role: m?.role,
      myNickname: m?.nickname,
      isOwner: m?.role == 'owner' || updated.ownerId == _user.id,
    );
  }

  @override
  Future<Kitchen> updateKitchenInventoryMode(int kitchenId, String inventoryMode) async {
    final idx = _kitchens.indexWhere((k) => k.id == kitchenId);
    if (idx < 0) throw Exception('kitchen_not_found');
    final updated = _kitchens[idx].copyWith(inventoryMode: inventoryMode);
    _kitchens[idx] = updated;
    _notify();
    final m = _members.where((e) => e.kitchenId == kitchenId && e.userId == _user.id).firstOrNull;
    return updated.copyWith(
      memberId: m?.id,
      role: m?.role,
      myNickname: m?.nickname,
      isOwner: m?.role == 'owner' || updated.ownerId == _user.id,
    );
  }

  @override
  Future<Kitchen> updateKitchenStatus(
    int kitchenId, {
    required String openStatus,
    String? bookingHours,
  }) async {
    final idx = _kitchens.indexWhere((k) => k.id == kitchenId);
    if (idx < 0) throw Exception('kitchen_not_found');
    final updated = _kitchens[idx].copyWith(
      openStatus: openStatus,
      bookingHours: bookingHours?.trim(),
    );
    _kitchens[idx] = updated;
    _notify();
    final m = _members.where((e) => e.kitchenId == kitchenId && e.userId == _user.id).firstOrNull;
    return updated.copyWith(
      memberId: m?.id,
      role: m?.role,
      myNickname: m?.nickname,
      isOwner: m?.role == 'owner' || updated.ownerId == _user.id,
    );
  }

  @override
  Future<void> deleteKitchen(int kitchenId) async {
    _kitchens.removeWhere((k) => k.id == kitchenId);
    _members.removeWhere((m) => m.kitchenId == kitchenId);
    _categories.removeWhere((c) => c.kitchenId == kitchenId);
    _dishes.removeWhere((d) => d.kitchenId == kitchenId);
    _ingredients.removeWhere((i) => i.kitchenId == kitchenId);
    _recipes.removeWhere((r) => r.kitchenId == kitchenId);
    _invites.remove(kitchenId);
    _notify();
  }

  String _randomCode() {
    const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    final rand = Random();
    return List.generate(8, (_) => chars[rand.nextInt(chars.length)]).join();
  }

  @override
  Future<KitchenInvite> getKitchenInvite(int kitchenId) async {
    return _invites.putIfAbsent(
      kitchenId,
      () => KitchenInvite(
        kitchenId: kitchenId,
        inviteCode: _randomCode(),
        createdAt: DateTime.now(),
      ),
    );
  }

  @override
  Future<KitchenInvite> resetKitchenInvite(int kitchenId) async {
    final now = DateTime.now();
    final inv = KitchenInvite(
      kitchenId: kitchenId,
      inviteCode: _randomCode(),
      createdAt: _invites[kitchenId]?.createdAt ?? now,
      rotatedAt: now,
    );
    _invites[kitchenId] = inv;
    return inv;
  }

  @override
  Future<List<KitchenInviteLink>> fetchKitchenInvites(int kitchenId) async {
    return _inviteLinks.where((l) => l.kitchenId == kitchenId).toList().reversed.toList();
  }

  @override
  Future<KitchenInviteLink> createKitchenInvite(
    int kitchenId, {
    String role = 'guest',
    String label = '',
    int? expiresInDays,
    int? maxUses,
  }) async {
    final normalizedRole = role == 'chef' ? 'chef' : 'guest';
    final code = _randomCode();
    final now = DateTime.now();
    final link = KitchenInviteLink(
      id: _nextId(),
      kitchenId: kitchenId,
      code: code,
      role: normalizedRole,
      scope: normalizedRole == 'guest' ? 'h5_order' : 'join',
      label: label.trim().isNotEmpty
          ? label.trim()
          : (normalizedRole == 'chef' ? '共同主厨邀请' : '亲友点菜邀请'),
      expiresAt: expiresInDays != null ? now.add(Duration(days: expiresInDays)) : null,
      maxUses: maxUses,
      createdAt: now,
      isActive: true,
      shareUrl: 'https://tablejo.com/invite/$code',
    );
    _inviteLinks.add(link);
    _notify();
    return link;
  }

  @override
  Future<void> revokeKitchenInvite(int inviteId) async {
    final idx = _inviteLinks.indexWhere((l) => l.id == inviteId);
    if (idx < 0) throw Exception('invite_code_not_found');
    final old = _inviteLinks[idx];
    _inviteLinks[idx] = KitchenInviteLink(
      id: old.id,
      kitchenId: old.kitchenId,
      code: old.code,
      role: old.role,
      scope: old.scope,
      label: old.label,
      expiresAt: old.expiresAt,
      maxUses: old.maxUses,
      useCount: old.useCount,
      revokedAt: DateTime.now(),
      createdAt: old.createdAt,
      isActive: false,
      shareUrl: old.shareUrl,
    );
    if (_invites[old.kitchenId]?.inviteCode == old.code) {
      _invites.remove(old.kitchenId);
    }
    _notify();
  }

  @override
  Future<Kitchen> joinKitchenByCode(String code, {String nickname = ''}) async {
    final normalized = code.trim().toUpperCase();
    int? kitchenId;
    String joinRole = 'guest';

    final link = _inviteLinks.where((l) => l.code.toUpperCase() == normalized).firstOrNull;
    if (link != null) {
      if (link.revokedAt != null) throw Exception('invite_revoked');
      if (link.expiresAt != null && !link.expiresAt!.isAfter(DateTime.now())) {
        throw Exception('invite_expired');
      }
      if (link.maxUses != null && link.useCount >= link.maxUses!) {
        throw Exception('invite_exhausted');
      }
      kitchenId = link.kitchenId;
      joinRole = link.role;
    } else {
      final match = _invites.values.where((e) => e.inviteCode.toUpperCase() == normalized).firstOrNull;
      if (match == null) throw Exception('invite_code_not_found');
      kitchenId = match.kitchenId;
      joinRole = 'guest';
    }

    final kitchen = _kitchens.where((k) => k.id == kitchenId).firstOrNull;
    if (kitchen == null) throw Exception('kitchen_not_found');
    final existing = _members.indexWhere((m) => m.kitchenId == kitchen.id && m.userId == _user.id);
    final nick = nickname.trim().isEmpty ? (joinRole == 'chef' ? '共同主厨' : '食客') : nickname.trim();
    if (existing >= 0) {
      final old = _members[existing];
      final nextRole = old.isOwner
          ? 'owner'
          : (old.isChef || joinRole == 'chef')
              ? 'chef'
              : 'guest';
      _members[existing] = KitchenMember(
        id: old.id,
        kitchenId: old.kitchenId,
        userId: old.userId,
        role: nextRole,
        nickname: nick,
        createdAt: old.createdAt,
      );
    } else {
      _members.add(
        KitchenMember(
          id: _nextId(),
          kitchenId: kitchen.id,
          userId: _user.id,
          role: joinRole,
          nickname: nick,
          createdAt: DateTime.now(),
        ),
      );
    }
    _notify();
    final myMem = _members.where((m) => m.kitchenId == kitchen.id && m.userId == _user.id).firstOrNull;
    return kitchen.copyWith(
      memberId: myMem?.id,
      role: myMem?.role,
      myNickname: myMem?.nickname,
      isOwner: myMem?.isOwner ?? false,
    );
  }

  @override
  Future<List<KitchenMember>> fetchMembers(int kitchenId) async {
    return _members.where((m) => m.kitchenId == kitchenId).toList();
  }

  @override
  Future<KitchenMember> updateMemberNickname(int memberId, String nickname) async {
    final idx = _members.indexWhere((m) => m.id == memberId);
    if (idx < 0) throw Exception('没有找到该成员');
    final old = _members[idx];
    final updated = KitchenMember(
      id: old.id,
      kitchenId: old.kitchenId,
      userId: old.userId,
      role: old.role,
      nickname: nickname.trim(),
      createdAt: old.createdAt,
    );
    _members[idx] = updated;
    _notify();
    return updated;
  }

  @override
  Future<KitchenMember> updateMemberRole(int memberId, String role) async {
    final idx = _members.indexWhere((m) => m.id == memberId);
    if (idx < 0) throw Exception('member_not_found');
    final old = _members[idx];
    if (old.isOwner) throw Exception('cannot_change_owner_role');
    if (role != 'chef' && role != 'guest') throw Exception('invalid_role');
    final updated = KitchenMember(
      id: old.id,
      kitchenId: old.kitchenId,
      userId: old.userId,
      role: role,
      nickname: old.nickname,
      createdAt: old.createdAt,
    );
    _members[idx] = updated;
    _notify();
    return updated;
  }

  @override
  Future<void> removeMember(int memberId) async {
    final target = _members.where((m) => m.id == memberId).firstOrNull;
    if (target != null && target.isOwner) throw Exception('cannot_remove_owner');
    _members.removeWhere((m) => m.id == memberId);
    _notify();
  }

  @override
  Future<Map<int, DishAvailability>> fetchKitchenAvailability(int kitchenId) async {
    final kitchen = _kitchens.where((k) => k.id == kitchenId).firstOrNull;
    final dishes = _dishes.where((d) => d.kitchenId == kitchenId).toList();
    final ings = _ingredients.where((i) => i.kitchenId == kitchenId).toList();
    final recipes = _recipes.where((r) => r.kitchenId == kitchenId).toList();
    return buildAvailability(
      dishes,
      ings,
      recipes,
      linkIngredients: kitchen?.linkIngredients ?? true,
          smart: kitchen?.isSmartMode ?? false,
    );
  }

  @override
  Future<List<Category>> fetchCategories(int kitchenId, {bool publicOnly = false}) async {
    final list = _categories.where((c) => c.kitchenId == kitchenId && (!publicOnly || c.isPublic)).toList();
    list.sort((a, b) => a.sortOrder != b.sortOrder ? a.sortOrder.compareTo(b.sortOrder) : a.id.compareTo(b.id));
    return list;
  }

  @override
  Future<Category> createCategory(int kitchenId, String name, {bool isPublic = true}) async {
    final cat = Category(
      id: _nextId(),
      kitchenId: kitchenId,
      name: name.trim(),
      isPublic: isPublic,
      sortOrder: _categories.where((c) => c.kitchenId == kitchenId).length + 1,
    );
    _categories.add(cat);
    _notify();
    return cat;
  }

  @override
  Future<Category> updateCategory(int categoryId, {String? name, bool? isPublic}) async {
    final idx = _categories.indexWhere((c) => c.id == categoryId);
    if (idx < 0) throw Exception('分类不存在');
    final updated = _categories[idx].copyWith(name: name, isPublic: isPublic);
    _categories[idx] = updated;
    _notify();
    return updated;
  }

  @override
  Future<void> deleteCategory(int categoryId) async {
    _categories.removeWhere((c) => c.id == categoryId);
    for (var i = 0; i < _dishes.length; i++) {
      if (_dishes[i].categoryId == categoryId) {
        _dishes[i] = _dishes[i].copyWith(clearCategory: true);
      }
    }
    _notify();
  }

  @override
  Future<List<Dish>> fetchDishes(
    int kitchenId, {
    bool publicOnly = false,
    List<String> tags = const [],
    String tagMode = 'all',
  }) async {
    final list = _dishes.where((d) {
      if (d.kitchenId != kitchenId) return false;
      if (publicOnly && !d.isPublic) return false;
      if (tags.isNotEmpty) {
        if (tagMode == 'any') {
          if (!tags.any((t) => d.tags.contains(t))) return false;
        } else {
          if (!tags.every((t) => d.tags.contains(t))) return false;
        }
      }
      return true;
    }).toList();
    list.sort((a, b) => a.sortOrder != b.sortOrder ? a.sortOrder.compareTo(b.sortOrder) : a.id.compareTo(b.id));
    return list;
  }

  @override
  Future<Dish?> fetchDish(int dishId) async {
    return _dishes.where((d) => d.id == dishId).firstOrNull;
  }

  @override
  Future<List<Dish>> searchDishes({
    String keyword = '',
    int? kitchenId,
    List<String> tags = const [],
    String tagMode = 'all',
  }) async {
    final kw = keyword.trim().toLowerCase();
    if (kw.isEmpty && tags.isEmpty) return [];
    final myKitchenIds = _members.where((m) => m.userId == _user.id).map((m) => m.kitchenId).toSet();
    return _dishes.where((d) {
      if (kitchenId != null && d.kitchenId != kitchenId) return false;
      if (!AppConfig.enablePublicKitchens && !myKitchenIds.contains(d.kitchenId)) return false;
      if (kw.isNotEmpty &&
          !d.name.toLowerCase().contains(kw) &&
          !d.description.toLowerCase().contains(kw)) {
        return false;
      }
      if (tags.isNotEmpty) {
        if (tagMode == 'any') {
          if (!tags.any((t) => d.tags.contains(t))) return false;
        } else {
          if (!tags.every((t) => d.tags.contains(t))) return false;
        }
      }
      return true;
    }).toList();
  }

  @override
  Future<List<TagCount>> listKitchenTags({int kitchenId = 0}) async {
    final counts = <String, int>{};
    for (final d in _dishes) {
      if (kitchenId != 0 && d.kitchenId != kitchenId) continue;
      for (final tag in d.tags) {
        counts[tag] = (counts[tag] ?? 0) + 1;
      }
    }
    final list = counts.entries.map((e) => TagCount(name: e.key, count: e.value)).toList();
    list.sort((a, b) => b.count != a.count ? b.count.compareTo(a.count) : a.name.compareTo(b.name));
    return list;
  }

  @override
  Future<Dish> createDish({
    required int kitchenId,
    int? categoryId,
    required String name,
    String description = '',
    String recipe = '',
    List<String> imagePaths = const [],
    List<String> tags = const [],
    bool isPublic = true,
    bool isRecipePublic = true,
    bool isAvailable = true,
    bool isSignature = false,
  }) async {
    final dish = Dish(
      id: _nextId(),
      kitchenId: kitchenId,
      categoryId: categoryId,
      name: name.trim(),
      description: description.trim(),
      recipe: recipe.trim(),
      imagePath: imagePaths.isNotEmpty ? imagePaths.first : null,
      imagePaths: List<String>.from(imagePaths),
      tags: List<String>.from(tags),
      isPublic: isPublic,
      isRecipePublic: isRecipePublic,
      isAvailable: isAvailable,
      isSignature: isSignature,
      sortOrder: _dishes.where((d) => d.kitchenId == kitchenId).length + 1,
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );
    _dishes.add(dish);
    _notify();
    return dish;
  }

  @override
  Future<Dish> updateDish(
    int dishId, {
    int? categoryId,
    bool clearCategory = false,
    String? name,
    String? description,
    String? recipe,
    List<String>? imagePaths,
    List<String>? tags,
    bool? isPublic,
    bool? isRecipePublic,
    bool? isAvailable,
    bool? isSignature,
  }) async {
    final idx = _dishes.indexWhere((d) => d.id == dishId);
    if (idx < 0) throw Exception('菜品不存在');
    final updated = _dishes[idx].copyWith(
      categoryId: categoryId,
      clearCategory: clearCategory,
      name: name?.trim(),
      description: description?.trim(),
      recipe: recipe?.trim(),
      imagePath: imagePaths != null ? (imagePaths.isNotEmpty ? imagePaths.first : null) : null,
      imagePaths: imagePaths,
      tags: tags,
      isPublic: isPublic,
      isRecipePublic: isRecipePublic,
      isAvailable: isAvailable,
      isSignature: isSignature,
      updatedAt: DateTime.now(),
    );
    _dishes[idx] = updated;
    _notify();
    return updated;
  }

  @override
  Future<void> deleteDish(int dishId) async {
    _dishes.removeWhere((d) => d.id == dishId);
    _recipes.removeWhere((r) => r.dishId == dishId);
    _notify();
  }

  @override
  Future<void> reorderKitchenItems(int kitchenId, String kind, List<int> ids, List<int> expectedIds) async {
    if (kind == 'categories') {
      for (var i = 0; i < ids.length; i++) {
        final idx = _categories.indexWhere((c) => c.id == ids[i] && c.kitchenId == kitchenId);
        if (idx >= 0) _categories[idx] = _categories[idx].copyWith(sortOrder: i + 1);
      }
    } else {
      for (var i = 0; i < ids.length; i++) {
        final idx = _dishes.indexWhere((d) => d.id == ids[i] && d.kitchenId == kitchenId);
        if (idx >= 0) _dishes[idx] = _dishes[idx].copyWith(sortOrder: i + 1);
      }
    }
    _notify();
  }

  String _storeLocalImage(Uint8List bytes, String filename, String prefix) {
    final ext = filename.contains('.') ? filename.split('.').last.toLowerCase() : 'jpg';
    final mime = ext == 'png' ? 'image/png' : (ext == 'webp' ? 'image/webp' : 'image/jpeg');
    final path = '$prefix://${_nextId()}-$filename';
    _uploadedImages[path] = bytes;
    _uploadedDataUris[path] = 'data:$mime;base64,${base64Encode(bytes)}';
    return path;
  }

  @override
  Future<String> uploadDishImage(Uint8List bytes, String filename) async {
    return _storeLocalImage(bytes, filename, 'demo-image');
  }

  @override
  Future<String> uploadKitchenCover(Uint8List bytes, String filename) async {
    return _storeLocalImage(bytes, filename, 'demo-cover');
  }

  @override
  Future<Map<String, String>> signImageUrls(List<String> paths) async {
    await _ensurePersistedCoversLoaded();
    final map = <String, String>{};
    for (final p in paths) {
      if (p.isEmpty) continue;
      if (p.startsWith('http') || p.startsWith('data:image/')) {
        map[p] = p;
      } else if (_uploadedDataUris.containsKey(p)) {
        map[p] = _uploadedDataUris[p]!;
      }
    }
    return map;
  }

  @override
  Future<List<Ingredient>> fetchIngredients(int kitchenId) async {
    final list = _ingredients.where((i) => i.kitchenId == kitchenId).toList();
    list.sort((a, b) => a.sortOrder != b.sortOrder ? a.sortOrder.compareTo(b.sortOrder) : a.id.compareTo(b.id));
    return list;
  }

  @override
  Future<Ingredient> createIngredient({
    required int kitchenId,
    required String name,
    required String unit,
    required double initialStock,
    double alertThreshold = 0,
    DateTime? expiresAt,
  }) async {
    final ing = Ingredient(
      id: _nextId(),
      kitchenId: kitchenId,
      name: name.trim(),
      unit: unit.trim().isEmpty ? '份' : unit.trim(),
      stock: initialStock,
      alertThreshold: alertThreshold,
      expiresAt: expiresAt,
      sortOrder: _ingredients.where((i) => i.kitchenId == kitchenId).length + 1,
    );
    _ingredients.add(ing);
    if (initialStock > 0) {
      _stockLogs.insert(
        0,
        StockLog(
          id: _nextId(),
          ingredientId: ing.id,
          mode: 'recount',
          change: initialStock,
          balance: initialStock,
          reason: '初始记录',
          createdAt: DateTime.now(),
        ),
      );
    }
    _notify();
    return ing;
  }

  @override
  Future<Ingredient> updateIngredient(
    int ingredientId, {
    required String name,
    required String unit,
    required double alertThreshold,
    DateTime? expiresAt,
    bool clearExpiresAt = false,
  }) async {
    final idx = _ingredients.indexWhere((i) => i.id == ingredientId);
    if (idx < 0) throw Exception('ingredient_not_found');
    final updated = _ingredients[idx].copyWith(
      name: name.trim(),
      unit: unit.trim(),
      alertThreshold: alertThreshold,
      expiresAt: expiresAt,
      clearExpiresAt: clearExpiresAt,
    );
    _ingredients[idx] = updated;
    _notify();
    return updated;
  }

  @override
  Future<void> deleteIngredient(int ingredientId) async {
    _ingredients.removeWhere((i) => i.id == ingredientId);
    _recipes.removeWhere((r) => r.ingredientId == ingredientId);
    _notify();
  }

  @override
  Future<double> adjustStock({
    required int ingredientId,
    required String mode,
    required double value,
    double? expectedStock,
    String reason = '',
    String? requestId,
  }) async {
    final idx = _ingredients.indexWhere((i) => i.id == ingredientId);
    if (idx < 0) throw Exception('ingredient_not_found');
    final ing = _ingredients[idx];
    double after;
    double change;
    if (mode == 'delta') {
      if (value <= 0) throw Exception('value_invalid');
      change = value;
      after = round1(ing.stock + value);
    } else {
      if (value < 0) throw Exception('stock_negative');
      if (expectedStock != null && round1(expectedStock) != round1(ing.stock)) {
        throw Exception('stock_changed:${ing.stock}:$expectedStock');
      }
      after = round1(value);
      change = round1(after - ing.stock);
      if (change == 0) throw Exception('no_change');
    }
    _ingredients[idx] = ing.copyWith(stock: after);
    _stockLogs.insert(
      0,
      StockLog(
        id: _nextId(),
        ingredientId: ing.id,
        mode: mode,
        change: change,
        balance: after,
        reason: reason.trim().isEmpty ? (mode == 'delta' ? '买菜添置' : '核对余量') : reason.trim(),
        createdAt: DateTime.now(),
      ),
    );
    _notify();
    return after;
  }

  @override
  Future<List<StockLog>> fetchStockLogs(int ingredientId) async {
    return _stockLogs.where((l) => l.ingredientId == ingredientId).toList();
  }

  @override
  Future<List<DishIngredient>> fetchRecipes({int? kitchenId, int? dishId}) async {
    return _recipes.where((r) {
      if (dishId != null) return r.dishId == dishId;
      if (kitchenId != null) return r.kitchenId == kitchenId;
      return true;
    }).toList();
  }

  @override
  Future<void> replaceDishIngredients(int dishId, int kitchenId, List<DishIngredient> rows) async {
    _recipes.removeWhere((r) => r.dishId == dishId);
    for (final r in rows) {
      if (r.amount > 0) {
        _recipes.add(
          DishIngredient(
            id: _nextId(),
            kitchenId: kitchenId,
            dishId: dishId,
            ingredientId: r.ingredientId,
            amount: r.amount,
          ),
        );
      }
    }
    _notify();
  }

  @override
  Future<KitchenOrder> createOrder({
    required int kitchenId,
    required List<CartEntry> items,
    required String dinerName,
    String note = '',
    required String orderDate,
    required String mealTimeType,
    String? mealTimeStart,
    String? mealTimeEnd,
  }) async {
    if (items.isEmpty) throw Exception('order_items_required');
    final kitchen = _kitchens.where((k) => k.id == kitchenId).firstOrNull;
    if (kitchen == null) throw Exception('kitchen_not_found');
    if (!kitchen.canManage && kitchen.isClosed) throw Exception('kitchen_closed');
    if (!kitchen.canManage && kitchen.isReservationOnly && mealTimeType == 'asap') {
      throw Exception('reservation_time_required');
    }
    final err = validateMealSchedule(
      orderDate: orderDate,
      mealTimeType: mealTimeType,
      start: mealTimeStart,
      end: mealTimeEnd,
    );
    if (err != null) throw Exception(err);

    final orderId = _nextId();
    final orderItems = items
        .map(
          (e) => OrderItem(
            id: _nextId(),
            orderId: orderId,
            dishId: e.dish.id,
            dishName: e.dish.name,
            quantity: e.count,
          ),
        )
        .toList();

    final order = KitchenOrder(
      id: orderId,
      kitchenId: kitchenId,
      ownerId: kitchen.ownerId,
      dinerId: _user.id,
      dinerName: dinerName.trim().isEmpty ? '我' : dinerName.trim(),
      status: 'pending',
      note: note.trim(),
      orderDate: orderDate,
      mealTimeType: mealTimeType,
      mealTimeStart: mealTimeStart,
      mealTimeEnd: mealTimeEnd,
      createdAt: DateTime.now(),
      items: orderItems,
      kitchenName: kitchen.name,
    );
    _orders.insert(0, order);
    _notify();
    return order;
  }

  @override
  Future<List<KitchenOrder>> fetchMyOrders() async {
    return _orders.where((o) => o.dinerId == _user.id).toList();
  }

  @override
  Future<List<KitchenOrder>> fetchReceivedOrders(List<int> kitchenIds) async {
    final set = kitchenIds.toSet();
    return _orders.where((o) => set.contains(o.kitchenId)).toList();
  }

  @override
  Future<KitchenOrder?> fetchOrder(int orderId) async {
    return _orders.where((o) => o.id == orderId).firstOrNull;
  }

  @override
  Future<void> ackOrder(int orderId) async {
    final idx = _orders.indexWhere((o) => o.id == orderId);
    if (idx < 0) throw Exception('order_not_found');
    if (_orders[idx].status != 'pending') throw Exception('order_not_pending');
    _orders[idx] = _orders[idx].copyWith(ackedAt: _orders[idx].ackedAt ?? DateTime.now());
    _notify();
  }

  @override
  Future<AcceptOrderResult> acceptOrder(int orderId) async {
    final idx = _orders.indexWhere((o) => o.id == orderId);
    if (idx < 0) throw Exception('order_not_found');
    final order = _orders[idx];
    if (order.status != 'pending') throw Exception('order_not_pending');

    final kitchen = _kitchens.where((k) => k.id == order.kitchenId).firstOrNull;
    final mode = kitchen?.inventoryMode ?? ((kitchen?.linkIngredients ?? true) ? 'exact' : 'light');
    final isFuture = order.orderDate.compareTo(todayDateString()) > 0;
    var reservedCount = 0;
    var shoppingAdded = 0;

    if (mode != 'light') {
      final wanted = <int, int>{};
      for (final item in order.items) {
        if (item.dishId != null) {
          wanted[item.dishId!] = (wanted[item.dishId!] ?? 0) + item.quantity;
        }
      }
      final kitchenDishes = _dishes.where((d) => d.kitchenId == order.kitchenId).toList();
      final kitchenIngredients = _ingredients.where((i) => i.kitchenId == order.kitchenId).toList();
      final kitchenRecipes = _recipes.where((r) => r.kitchenId == order.kitchenId).toList();

      final needByIng = <int, double>{};
      for (final r in kitchenRecipes) {
        final qty = wanted[r.dishId] ?? 0;
        if (qty > 0 && r.amount > 0) {
          needByIng[r.ingredientId] = round1((needByIng[r.ingredientId] ?? 0) + r.amount * qty);
        }
      }

      if (mode == 'smart') {
        for (final entry in needByIng.entries) {
          final ing = kitchenIngredients.where((i) => i.id == entry.key).firstOrNull;
          if (ing != null && (ing.stockStatus == 'out' || ing.isExpired)) {
            _shoppingItems.insert(
              0,
              ShoppingListItem(
                id: _nextId(),
                kitchenId: order.kitchenId,
                ingredientId: ing.id,
                name: ing.name,
                unit: ing.unit,
                sourceType: 'order',
                sourceOrderIds: [orderId],
                note: '来自${order.dinerName}的点单',
              ),
            );
            shoppingAdded++;
          }
        }
      } else if (mode == 'exact' && isFuture) {
        final resMap = <int, double>{};
        for (final entry in needByIng.entries) {
          final iIdx = _ingredients.indexWhere((i) => i.id == entry.key);
          if (iIdx < 0) continue;
          final ing = _ingredients[iIdx];
          final avail = ing.availableStock;
          final toReserve = round1(min(avail, entry.value));
          final shortAmt = round1(max(0.0, entry.value - toReserve));
          if (toReserve > 0) {
            resMap[ing.id] = toReserve;
            _ingredients[iIdx] = ing.copyWith(reservedStock: round1(ing.reservedStock + toReserve));
            reservedCount++;
          }
          if (shortAmt > 0) {
            _shoppingItems.insert(
              0,
              ShoppingListItem(
                id: _nextId(),
                kitchenId: order.kitchenId,
                ingredientId: ing.id,
                name: ing.name,
                amount: shortAmt,
                unit: ing.unit,
                sourceType: 'order',
                sourceOrderIds: [orderId],
                note: '${order.orderDate} 预约备菜',
              ),
            );
            shoppingAdded++;
          }
        }
        if (resMap.isNotEmpty) _reservationsByOrder[orderId] = resMap;
      } else {
        final check = checkOrderAvailability(
          kitchenDishes,
          kitchenIngredients,
          kitchenRecipes,
          wanted,
          linkIngredients: true,
        );
        if (!check.ok) {
          return AcceptOrderResult(ok: false, problems: check.problems);
        }
        needByIng.forEach((ingId, amount) {
          final iIdx = _ingredients.indexWhere((i) => i.id == ingId);
          if (iIdx >= 0) {
            final ing = _ingredients[iIdx];
            final after = round1(ing.stock - amount);
            _ingredients[iIdx] = ing.copyWith(
              stock: after,
              stockStatus: after <= 0
                  ? 'out'
                  : (ing.alertThreshold > 0 && after <= ing.alertThreshold ? 'low' : 'in_stock'),
            );
            _stockLogs.insert(
              0,
              StockLog(
                id: _nextId(),
                ingredientId: ingId,
                mode: 'order',
                change: -round1(amount),
                balance: after,
                reason: '做菜用掉（${order.dinerName}点的）',
                createdAt: DateTime.now(),
              ),
            );
          }
        });
      }
    }

    final now = DateTime.now();
    _orders[idx] = order.copyWith(
      status: 'accepted',
      ackedAt: order.ackedAt ?? now,
      decidedAt: now,
    );
    _notify();
    return AcceptOrderResult(
      ok: true,
      isReservation: isFuture,
      reservedCount: reservedCount,
      shoppingAdded: shoppingAdded,
    );
  }

  @override
  Future<void> finishOrder(int orderId) async {
    final idx = _orders.indexWhere((o) => o.id == orderId);
    if (idx < 0) throw Exception('order_not_found');
    if (_orders[idx].status == 'done') return;
    if (_orders[idx].status != 'accepted') throw Exception('order_not_accepted');
    final reserved = _reservationsByOrder.remove(orderId);
    if (reserved != null) {
      reserved.forEach((ingId, amt) {
        final iIdx = _ingredients.indexWhere((i) => i.id == ingId);
        if (iIdx >= 0) {
          final ing = _ingredients[iIdx];
          final nextStock = max(0.0, round1(ing.stock - amt));
          final nextRes = max(0.0, round1(ing.reservedStock - amt));
          _ingredients[iIdx] = ing.copyWith(stock: nextStock, reservedStock: nextRes);
        }
      });
    }
    _orders[idx] = _orders[idx].copyWith(status: 'done', doneAt: DateTime.now());
    _notify();
  }

  @override
  Future<void> rejectOrder(int orderId, {String reason = ''}) async {
    final idx = _orders.indexWhere((o) => o.id == orderId);
    if (idx < 0) throw Exception('order_not_found');
    if (_orders[idx].status != 'pending') throw Exception('order_not_pending');
    _orders[idx] = _orders[idx].copyWith(
      status: 'rejected',
      rejectReason: reason.trim(),
      decidedAt: DateTime.now(),
    );
    _notify();
  }

  @override
  Future<void> cancelOrder(int orderId) async {
    final idx = _orders.indexWhere((o) => o.id == orderId);
    if (idx < 0) throw Exception('order_not_found');
    if (_orders[idx].status == 'accepted') throw Exception('order_already_accepted');
    if (_orders[idx].status != 'pending') throw Exception('order_not_cancelable');
    _orders[idx] = _orders[idx].copyWith(status: 'cancelled', cancelledAt: DateTime.now());
    _notify();
  }

  @override
  Future<void> reportShortage({
    required int kitchenId,
    required String dinerName,
    required List<DishShortageDetail> problems,
  }) async {
    for (final p in problems) {
      _shortages.insert(
        0,
        ShortageAlert(
          id: _nextId(),
          kitchenId: kitchenId,
          dinerName: dinerName.trim().isEmpty ? '朋友' : dinerName.trim(),
          dishName: p.dishes.isNotEmpty ? p.dishes : '菜品',
          ingredientName: p.ingredientName,
          needed: p.needed,
          stock: p.stock,
          createdAt: DateTime.now(),
        ),
      );
    }
    _notify();
  }

  @override
  Future<List<ShortageAlert>> fetchShortageAlerts({int? kitchenId}) async {
    return _shortages.where((s) => !s.isRead && (kitchenId == null || s.kitchenId == kitchenId)).toList();
  }

  @override
  Future<void> markShortageAlertsRead(List<int> ids) async {
    final set = ids.toSet();
    for (var i = 0; i < _shortages.length; i++) {
      if (set.contains(_shortages[i].id)) {
        final s = _shortages[i];
        _shortages[i] = ShortageAlert(
          id: s.id,
          kitchenId: s.kitchenId,
          dinerName: s.dinerName,
          dishName: s.dishName,
          ingredientName: s.ingredientName,
          needed: s.needed,
          stock: s.stock,
          isRead: true,
          createdAt: s.createdAt,
        );
      }
    }
    _notify();
  }

  @override
  Future<Map<int, KitchenBadge>> fetchKitchenBadges(List<int> kitchenIds) async {
    final map = <int, KitchenBadge>{};
    for (final id in kitchenIds) {
      final pending = _orders.where((o) => o.kitchenId == id && o.status == 'pending').length;
      final alerts = _shortages.where((s) => s.kitchenId == id && !s.isRead).length;
      map[id] = KitchenBadge(pending: pending, alerts: alerts);
    }
    return map;
  }

  @override
  Future<List<AppNotification>> fetchUnreadNotifications() async {
    return _notifications.where((n) => !n.isRead).toList();
  }

  @override
  Future<void> markNotificationsRead({List<int>? ids}) async {
    final set = ids?.toSet();
    for (var i = 0; i < _notifications.length; i++) {
      final n = _notifications[i];
      if (!n.isRead && (set == null || set.contains(n.id))) {
        _notifications[i] = AppNotification(
          id: n.id,
          kitchenId: n.kitchenId,
          orderId: n.orderId,
          title: n.title,
          body: n.body,
          isRead: true,
          createdAt: n.createdAt,
        );
      }
    }
    _notify();
  }

  @override
  Future<DishRating> submitDishRating({
    required int kitchenId,
    required int dishId,
    int? orderId,
    required int score,
    String comment = '',
    String raterName = '',
  }) async {
    final clamped = score.clamp(1, 5);
    final name = raterName.trim().isNotEmpty ? raterName.trim() : _user.displayName;
    final idx = _ratings.indexWhere(
      (r) => r.userId == _user.id && r.dishId == dishId && r.orderId == orderId,
    );
    final rating = DishRating(
      id: idx >= 0 ? _ratings[idx].id : _nextId(),
      kitchenId: kitchenId,
      dishId: dishId,
      orderId: orderId,
      userId: _user.id,
      raterName: name,
      score: clamped,
      comment: comment.trim(),
      createdAt: DateTime.now(),
    );
    if (idx >= 0) {
      _ratings[idx] = rating;
    } else {
      _ratings.insert(0, rating);
    }
    _notify();
    return rating;
  }

  @override
  Future<List<DishRating>> fetchDishRatings({
    int? kitchenId,
    int? dishId,
    int? orderId,
  }) async {
    final rows = _ratings.where((r) {
      if (kitchenId != null && r.kitchenId != kitchenId) return false;
      if (dishId != null && r.dishId != dishId) return false;
      if (orderId != null && r.orderId != orderId) return false;
      return true;
    }).toList();
    rows.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return rows;
  }

  @override
  Future<List<DishStats>> fetchDishStats({int? kitchenId}) async {
    final kitchenById = {for (final k in _kitchens) k.id: k};
    final myKitchenIds = _members.where((m) => m.userId == _user.id).map((m) => m.kitchenId).toSet();
    final targetDishes = _dishes.where((d) {
      if (kitchenId != null) return d.kitchenId == kitchenId;
      if (!AppConfig.enablePublicKitchens) return myKitchenIds.contains(d.kitchenId);
      final k = kitchenById[d.kitchenId];
      return k != null && ((k.isPublic && d.isPublic) || myKitchenIds.contains(d.kitchenId));
    }).toList();

    final orderCounts = <int, int>{};
    for (final o in _orders) {
      if (o.status == 'cancelled' || o.status == 'rejected') continue;
      for (final item in o.items) {
        if (item.dishId != null) {
          orderCounts[item.dishId!] = (orderCounts[item.dishId!] ?? 0) + item.quantity;
        }
      }
    }

    final list = targetDishes.map((d) {
      final dishRatings = _ratings.where((r) => r.dishId == d.id).toList();
      final avg = dishRatings.isEmpty
          ? 0.0
          : dishRatings.fold<int>(0, (s, r) => s + r.score) / dishRatings.length;
      return DishStats(
        dishId: d.id,
        kitchenId: d.kitchenId,
        dishName: d.name,
        kitchenName: kitchenById[d.kitchenId]?.name ?? '',
        avgScore: avg,
        ratingCount: dishRatings.length,
        orderCount: orderCounts[d.id] ?? 0,
      );
    }).toList();

    list.sort((a, b) {
      final scoreCmp = b.avgScore.compareTo(a.avgScore);
      if (scoreCmp != 0) return scoreCmp;
      final countCmp = b.ratingCount.compareTo(a.ratingCount);
      if (countCmp != 0) return countCmp;
      return b.orderCount.compareTo(a.orderCount);
    });
    return list;
  }

  @override
  Future<List<KitchenRatingSummary>> fetchAllKitchenStats() async {
    final myKitchenIds = _members.where((m) => m.userId == _user.id).map((m) => m.kitchenId).toSet();
    final visible = _kitchens
        .where((k) => AppConfig.enablePublicKitchens ? (k.isPublic || myKitchenIds.contains(k.id)) : myKitchenIds.contains(k.id))
        .toList();
    final list = visible.map((k) {
      final kRatings = _ratings.where((r) => r.kitchenId == k.id).toList();
      final avg = kRatings.isEmpty
          ? 0.0
          : kRatings.fold<int>(0, (s, r) => s + r.score) / kRatings.length;
      final kOrders = _orders
          .where((o) => o.kitchenId == k.id && o.status != 'cancelled' && o.status != 'rejected')
          .length;
      final kDishes = _dishes.where((d) => d.kitchenId == k.id && d.isPublic).length;
      return KitchenRatingSummary(
        kitchenId: k.id,
        kitchenName: k.name,
        avgScore: avg,
        ratingCount: kRatings.length,
        totalOrders: kOrders,
        dishCount: kDishes,
      );
    }).toList();

    list.sort((a, b) {
      final scoreCmp = b.avgScore.compareTo(a.avgScore);
      if (scoreCmp != 0) return scoreCmp;
      return b.ratingCount.compareTo(a.ratingCount);
    });
    return list;
  }

  @override
  Future<KitchenOrder?> simulateFriendOrder() async {
    final myKitchens = await fetchMyKitchens();
    Kitchen? target;
    List<Dish> available = [];
    for (final kitchen in myKitchens.where((k) => k.canManage && !k.isClosed)) {
      available = (await fetchDishes(kitchen.id)).where((d) => d.isAvailable).toList();
      if (available.isNotEmpty) {
        target = kitchen;
        break;
      }
    }
    if (target == null) return null;

    final friends = ['小雨', '阿明', '老陈', '林琳'];
    final notes = ['少放盐', '多焖点米饭', '微辣，不放香菜', '带了饮料过来'];
    final rand = Random();
    final picked = available.take(min(2, available.length)).toList();
    final friend = friends[rand.nextInt(friends.length)];
    final orderId = _nextId();
    final order = KitchenOrder(
      id: orderId,
      kitchenId: target.id,
      ownerId: target.ownerId,
      dinerId: 'friend-${rand.nextInt(999)}',
      dinerName: friend,
      status: 'pending',
      note: notes[rand.nextInt(notes.length)],
      orderDate: todayDateString(),
      mealTimeType: 'point',
      mealTimeStart: '19:00',
      createdAt: DateTime.now(),
      kitchenName: target.name,
      items: picked
          .map(
            (d) => OrderItem(
              id: _nextId(),
              orderId: orderId,
              dishId: d.id,
              dishName: d.name,
              quantity: 1,
            ),
          )
          .toList(),
    );
    _orders.insert(0, order);
    _notifications.insert(
      0,
      AppNotification(
        id: _nextId(),
        kitchenId: target.id,
        orderId: orderId,
        title: '$friend 刚点了菜',
        body: '${order.dishesSummary} · 想吃 19:00',
        createdAt: DateTime.now(),
      ),
    );
    _notify();
    return order;
  }

  // ---------- Phase 3: AI Quick Menu Creation (Demo Mode) ----------

  @override
  Future<AiServiceStatus> fetchAiStatus() async {
    return AiServiceStatus(
      configured: false,
      provider: 'demo_local',
      textModel: 'demo-culinary-parser',
      visionModel: 'demo-vision-fallback',
      dailyQuota: 50,
      usedToday: _aiUsedToday,
      remainingToday: max(0, 50 - _aiUsedToday),
    );
  }

  List<String> _demoSplitNames(String prompt) {
    var cleaned = prompt
        .replaceAll('\r\n', '\n')
        .replaceFirst(
          RegExp(
            r'^(?:请)?(?:帮我)?(?:(?:我们|我)?(?:今天|今晚|明天|这周|周末|平时|家里)?(?:打算|准备|想要|想|要|会|最拿手|拿手)?(?:做|烧|炒|加|添加|创建|生成|建|来)?(?:一下|几个|几道|一份|一些)?(?:拿手菜|私房菜|菜单|菜品|菜)?(?:有|是)?\s*[:：]?\s*)+',
          ),
          '',
        )
        .replaceAll(RegExp(r'[，,。；;]\s*(?:偏|都是|整体|口味|风格|主打|适合)[^，,。；;\n]{0,20}$'), '')
        .trim();
    cleaned = cleaned
        .replaceAll(RegExp(r'(?:^|\n)\s*\d+\s*[\.、)\）]\s*'), '\n')
        .replaceAll(RegExp(r'(?:还有|以及|另外|加上|再来(?:一道|个)?|配(?:一道|个)?|和|跟)'), '、')
        .replaceAll(RegExp(r'[，,;；。！？!?\n]+'), '、');
    final out = <String>[];
    for (final raw in cleaned.split('、')) {
      final p = raw
          .replaceFirst(RegExp(r'^(?:一道|一个|一份|再来|想吃|打算做|准备做|要做|做个|炒个|炖个|煮个|拌个|蒸个)'), '')
          .replaceFirst(RegExp(r'(?:吧|哦|呀|呢|啦|即可|就行了|就好了)$'), '')
          .trim();
      if (p.length >= 2 && p.length <= 28 && !out.contains(p)) {
        out.add(p);
      }
    }
    return out;
  }

  AiDishDraft _demoBuildDraft(
    int batchId,
    int kitchenId,
    String name, {
    List<String> imagePaths = const [],
    double confidence = 0.88,
  }) {
    String cat = '家常热菜';
    final tags = <String>['家常'];
    bool sig = false;
    var desc = '自家小馆现炒「$name」，热气腾腾的熟悉家常味。';
    var recipe = '1. 备好「$name」所需主料与配料。\n2. 按自家习惯火候烹调调味。\n3. 装盘趁热上桌。';
    var ings = <AiSuggestedIngredient>[];

    if (RegExp(r'(汤|羹|煲|炖)').hasMatch(name)) {
      cat = '暖胃汤羹';
      tags.add('暖胃');
      desc = '慢火细煲「$name」，汤鲜味醇、温暖舒心。';
    } else if (RegExp(r'(凉拌|拍|沙拉|口水)').hasMatch(name)) {
      cat = '清爽凉菜';
      tags.add('清爽');
      desc = '现拌「$name」，清爽开胃、解腻提鲜。';
    } else if (RegExp(r'(红烧肉|排骨|酸菜鱼|清蒸|水煮|牛排)').hasMatch(name)) {
      cat = '招牌硬菜';
      tags.add('招牌');
      sig = true;
      desc = '私房拿手「$name」，火候讲究、香气浓郁，聚餐必点。';
    } else if (RegExp(r'(西兰花|青菜|土豆丝|素)').hasMatch(name)) {
      cat = '清爽素菜';
      tags.add('素菜');
    } else if (RegExp(r'(饭|面|饺|饼)').hasMatch(name)) {
      cat = '主食面点';
      tags.add('主食');
    }

    if (name.contains('红烧肉')) {
      ings = const [
        AiSuggestedIngredient(name: '五花肉', amount: 500, unit: 'g'),
        AiSuggestedIngredient(name: '冰糖', amount: 25, unit: 'g'),
      ];
      recipe = '1. 五花肉切块焯水去腥。\n2. 炒糖色后下肉煸炒上色。\n3. 加调料与开水小火慢炖 45 分钟收汁。';
    } else if (name.contains('番茄炒蛋') || name.contains('西红柿炒鸡蛋')) {
      ings = const [
        AiSuggestedIngredient(name: '番茄', amount: 2, unit: '个'),
        AiSuggestedIngredient(name: '鸡蛋', amount: 3, unit: '个'),
      ];
      recipe = '1. 鸡蛋打散滑炒盛出。\n2. 番茄炒出沙汁加盐糖提鲜。\n3. 倒回鸡蛋翻匀撒葱花出锅。';
    }

    return AiDishDraft(
      id: _nextId(),
      batchId: batchId,
      kitchenId: kitchenId,
      name: name,
      categoryName: cat,
      description: desc,
      recipe: recipe,
      tags: tags,
      imagePaths: imagePaths,
      suggestedIngredients: ings,
      isSignature: sig,
      confidence: confidence,
    );
  }

  @override
  Future<AiGenerationResponse> generateAiTextMenu(
    int kitchenId, {
    required String prompt,
    int maxDishes = 15,
  }) async {
    final trimmed = prompt.trim();
    if (trimmed.isEmpty) throw Exception('ai_prompt_required');
    final names = _demoSplitNames(trimmed).take(maxDishes).toList();
    final finalNames = names.isNotEmpty ? names : [trimmed.substring(0, min(trimmed.length, 24))];
    final batchId = _nextId();
    final drafts = finalNames.map((n) => _demoBuildDraft(batchId, kitchenId, n)).toList();
    const warning = '当前为本地演示模式，已使用智能菜谱解析生成草稿，确认后才会加入正式菜单。';
    final batch = AiMenuBatch(
      id: batchId,
      kitchenId: kitchenId,
      mode: 'text',
      provider: 'demo_local',
      model: 'demo-culinary-parser',
      degraded: false,
      warning: warning,
      sourceSummary: trimmed,
      status: 'draft',
      createdAt: DateTime.now(),
      drafts: drafts,
    );
    _aiBatches.insert(0, batch);
    _aiUsedToday++;
    _notify();
    return AiGenerationResponse(
      batch: batch,
      warning: warning,
      dailyQuota: 50,
      usedToday: _aiUsedToday,
      remainingToday: max(0, 50 - _aiUsedToday),
    );
  }

  @override
  Future<AiGenerationResponse> recognizeAiPhotos(
    int kitchenId, {
    List<String> imagePaths = const [],
    String hint = '',
    String mode = 'photo',
    String recipeText = '',
  }) async {
    if (mode != 'recipe_extract' && imagePaths.isEmpty) {
      throw Exception('ai_images_required');
    }
    if (mode == 'recipe_extract' && imagePaths.isEmpty && recipeText.trim().isEmpty) {
      throw Exception('ai_prompt_required');
    }
    final batchId = _nextId();
    final drafts = <AiDishDraft>[];
    if (mode == 'recipe_extract') {
      final lines = recipeText
          .split('\n')
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toList();
      final name = lines.isNotEmpty
          ? lines.first.replaceFirst(RegExp(r'^(?:菜名|名称)[:：]\s*'), '').trim()
          : '待整理菜谱';
      drafts.add(
        _demoBuildDraft(
          batchId,
          kitchenId,
          name.isEmpty ? '待整理菜谱' : name,
          imagePaths: imagePaths,
          confidence: lines.isNotEmpty ? 0.86 : 0.45,
        ).copyWith(recipe: recipeText.trim().isNotEmpty ? recipeText.trim() : null),
      );
    } else {
      final hintedNames = hint.trim().isNotEmpty ? _demoSplitNames(hint) : <String>[];
      for (var i = 0; i < imagePaths.length; i++) {
        final name = i < hintedNames.length ? hintedNames[i] : '待命名菜品 ${i + 1}';
        drafts.add(
          _demoBuildDraft(
            batchId,
            kitchenId,
            name,
            imagePaths: [imagePaths[i]],
            confidence: i < hintedNames.length ? 0.78 : 0.45,
          ),
        );
      }
    }
    const warning = '演示模式未连接云端视觉大模型，已为你保留照片/文本生成草稿，可直接编辑后确认。';
    final batch = AiMenuBatch(
      id: batchId,
      kitchenId: kitchenId,
      mode: mode == 'photo' && imagePaths.length > 1 ? 'batch_photo' : mode,
      provider: 'demo_local',
      model: 'demo-vision-fallback',
      degraded: true,
      warning: warning,
      sourceSummary: recipeText.isNotEmpty ? recipeText : (hint.isNotEmpty ? hint : '照片 ${imagePaths.length} 张'),
      status: 'draft',
      createdAt: DateTime.now(),
      drafts: drafts,
    );
    _aiBatches.insert(0, batch);
    _aiUsedToday++;
    _notify();
    return AiGenerationResponse(
      batch: batch,
      warning: warning,
      dailyQuota: 50,
      usedToday: _aiUsedToday,
      remainingToday: max(0, 50 - _aiUsedToday),
    );
  }

  @override
  Future<List<AiMenuBatch>> fetchAiDraftBatches(int kitchenId) async {
    return _aiBatches
        .where((b) => b.kitchenId == kitchenId && b.status == 'draft' && b.drafts.isNotEmpty)
        .toList();
  }

  @override
  Future<void> discardAiBatch(int kitchenId, int batchId) async {
    _aiBatches.removeWhere((b) => b.kitchenId == kitchenId && b.id == batchId);
    _notify();
  }

  @override
  Future<AiConfirmResult> confirmAiBatch(
    int kitchenId,
    int batchId,
    List<AiDraftConfirmItem> drafts,
  ) async {
    final idx = _aiBatches.indexWhere((b) => b.kitchenId == kitchenId && b.id == batchId);
    if (idx < 0) throw Exception('ai_batch_not_found');
    if (_aiBatches[idx].status != 'draft') throw Exception('ai_batch_already_confirmed');
    if (drafts.isEmpty) throw Exception('ai_drafts_required');

    final createdDishes = <Dish>[];
    final createdCategories = <Category>[];
    var linkedCount = 0;

    for (final item in drafts) {
      if (item.name.trim().isEmpty) continue;
      int? catId;
      if (item.categoryName.trim().isNotEmpty) {
        final existingCat = _categories
            .where(
              (c) =>
                  c.kitchenId == kitchenId &&
                  c.name.trim().toLowerCase() == item.categoryName.trim().toLowerCase(),
            )
            .firstOrNull;
        if (existingCat != null) {
          catId = existingCat.id;
        } else {
          final created = await createCategory(kitchenId, item.categoryName.trim());
          catId = created.id;
          createdCategories.add(created);
        }
      }

      var finalRecipe = item.recipe.trim();
      if (item.suggestedIngredients.isNotEmpty &&
          !item.linkIngredients &&
          !finalRecipe.contains('参考用料')) {
        final summary = item.suggestedIngredients.map((e) => e.displayText).join('、');
        finalRecipe = finalRecipe.isNotEmpty ? '参考用料：$summary\n\n$finalRecipe' : '参考用料：$summary';
      }

      final dish = await createDish(
        kitchenId: kitchenId,
        categoryId: catId,
        name: item.name.trim(),
        description: item.description.trim(),
        recipe: finalRecipe,
        imagePaths: item.imagePaths,
        tags: item.tags,
        isSignature: item.isSignature,
      );
      createdDishes.add(dish);

      if (item.linkIngredients && item.suggestedIngredients.isNotEmpty) {
        final matched = <DishIngredient>[];
        for (final sug in item.suggestedIngredients) {
          final ing = _ingredients
              .where(
                (i) =>
                    i.kitchenId == kitchenId &&
                    i.name.trim().toLowerCase() == sug.name.trim().toLowerCase(),
              )
              .firstOrNull;
          if (ing != null && !matched.any((r) => r.ingredientId == ing.id)) {
            matched.add(
              DishIngredient(
                id: 0,
                kitchenId: kitchenId,
                dishId: dish.id,
                ingredientId: ing.id,
                amount: sug.amount,
              ),
            );
          }
        }
        if (matched.isNotEmpty) {
          await replaceDishIngredients(dish.id, kitchenId, matched);
          linkedCount += matched.length;
        }
      }
    }

    _aiBatches.removeAt(idx);
    _notify();
    return AiConfirmResult(
      createdDishes: createdDishes,
      createdCategories: createdCategories,
      linkedRecipeCount: linkedCount,
    );
  }

  // ---------- Phase 4: Three Modes, Prep Recommendations & Shopping List (Demo) ----------

  @override
  Future<Dish> updateDishPrepStatus(int dishId, String prepStatus) async {
    final idx = _dishes.indexWhere((d) => d.id == dishId);
    if (idx < 0) throw Exception('not_found');
    _dishes[idx] = _dishes[idx].copyWith(prepStatus: prepStatus);
    _notify();
    return _dishes[idx];
  }

  @override
  Future<Ingredient> updateIngredientStatus(int ingredientId, String stockStatus) async {
    final idx = _ingredients.indexWhere((i) => i.id == ingredientId);
    if (idx < 0) throw Exception('ingredient_not_found');
    _ingredients[idx] = _ingredients[idx].copyWith(stockStatus: stockStatus);
    _notify();
    return _ingredients[idx];
  }

  @override
  Future<void> releaseOrder(int orderId, {String reason = ''}) async {
    final idx = _orders.indexWhere((o) => o.id == orderId);
    if (idx < 0) throw Exception('order_not_found');
    if (_orders[idx].status != 'accepted') throw Exception('order_not_accepted');
    final reserved = _reservationsByOrder.remove(orderId);
    if (reserved != null) {
      reserved.forEach((ingId, amt) {
        final iIdx = _ingredients.indexWhere((i) => i.id == ingId);
        if (iIdx >= 0) {
          final ing = _ingredients[iIdx];
          _ingredients[iIdx] = ing.copyWith(reservedStock: max(0.0, round1(ing.reservedStock - amt)));
        }
      });
    }
    _shoppingItems.removeWhere(
      (s) => s.sourceType == 'order' && !s.checked && s.sourceOrderIds.length == 1 && s.sourceOrderIds.first == orderId,
    );
    _orders[idx] = _orders[idx].copyWith(
      status: 'cancelled',
      rejectReason: reason.trim(),
      cancelledAt: DateTime.now(),
    );
    _notify();
  }

  @override
  Future<PrepRecommendations> fetchPrepRecommendations(int kitchenId) async {
    final kitchen = _kitchens.where((k) => k.id == kitchenId).firstOrNull;
    final mode = kitchen?.inventoryMode ?? ((kitchen?.linkIngredients ?? true) ? 'exact' : 'light');
    final dishes = _dishes.where((d) => d.kitchenId == kitchenId && d.isAvailable).toList();
    final ings = _ingredients.where((i) => i.kitchenId == kitchenId).toList();
    final ingById = {for (final i in ings) i.id: i};
    final recipes = _recipes.where((r) => r.kitchenId == kitchenId).toList();

    final expiringPriority = <PrepRecommendationItem>[];
    final canMakeNow = <PrepRecommendationItem>[];
    final almostReady = <PrepRecommendationItem>[];
    final needBuy = <PrepRecommendationItem>[];

    for (final d in dishes) {
      if (d.prepStatus == 'unavailable') continue;
      if (mode == 'light') {
        if (d.prepStatus == 'ready') {
          canMakeNow.add(PrepRecommendationItem(
            dishId: d.id,
            dishName: d.name,
            imagePath: d.coverImage,
            isSignature: d.isSignature,
            prepStatus: d.prepStatus,
            bucket: 'can_make_now',
            reason: '已标记为今日可做',
          ));
        } else {
          needBuy.add(PrepRecommendationItem(
            dishId: d.id,
            dishName: d.name,
            imagePath: d.coverImage,
            isSignature: d.isSignature,
            prepStatus: d.prepStatus,
            bucket: 'need_buy',
            reason: d.prepStatus == 'reservation' ? '接受提前预约备菜' : '需提前买菜再做',
          ));
        }
        continue;
      }

      final rows = recipes.where((r) => r.dishId == d.id).toList();
      if (rows.isEmpty) {
        canMakeNow.add(PrepRecommendationItem(
          dishId: d.id,
          dishName: d.name,
          imagePath: d.coverImage,
          isSignature: d.isSignature,
          prepStatus: d.prepStatus,
          bucket: 'can_make_now',
          reason: '不限食材余量，随时可做',
        ));
        continue;
      }

      final missing = <PrepMissingIngredient>[];
      final expiringNames = <String>[];
      int? canMake;
      for (final r in rows) {
        final ing = ingById[r.ingredientId];
        if (ing == null || r.amount <= 0) continue;
        if (ing.isExpired) {
          missing.add(PrepMissingIngredient(
            ingredientId: ing.id,
            name: '${ing.name}（已过期）',
            shortAmount: mode == 'exact' ? round1(r.amount) : null,
            unit: ing.unit,
          ));
          continue;
        }
        if (ing.isExpiringSoon) expiringNames.add(ing.name);
        if (mode == 'smart') {
          if (ing.stockStatus == 'out') {
            missing.add(PrepMissingIngredient(ingredientId: ing.id, name: ing.name, unit: ing.unit));
          }
        } else {
          final possible = (ing.availableStock / r.amount).floor();
          canMake = canMake == null ? possible : min(canMake, possible);
          if (possible <= 0) {
            missing.add(PrepMissingIngredient(
              ingredientId: ing.id,
              name: ing.name,
              shortAmount: round1(max(0.0, r.amount - ing.availableStock)),
              unit: ing.unit,
            ));
          }
        }
      }

      if (missing.isEmpty) {
        if (expiringNames.isNotEmpty) {
          expiringPriority.add(PrepRecommendationItem(
            dishId: d.id,
            dishName: d.name,
            imagePath: d.coverImage,
            isSignature: d.isSignature,
            prepStatus: d.prepStatus,
            bucket: 'expiring_priority',
            reason: '优先消耗临期食材：${expiringNames.join('、')}',
            canMake: canMake,
          ));
        } else {
          canMakeNow.add(PrepRecommendationItem(
            dishId: d.id,
            dishName: d.name,
            imagePath: d.coverImage,
            isSignature: d.isSignature,
            prepStatus: d.prepStatus,
            bucket: 'can_make_now',
            reason: canMake != null ? '家里食材充足，可做 $canMake 份' : '家里食材齐全，现在可做',
            canMake: canMake,
          ));
        }
      } else if (missing.length <= 2) {
        almostReady.add(PrepRecommendationItem(
          dishId: d.id,
          dishName: d.name,
          imagePath: d.coverImage,
          isSignature: d.isSignature,
          prepStatus: d.prepStatus,
          bucket: 'almost_ready',
          reason: '只差 ${missing.length} 样：${missing.map((e) => e.name).join('、')}',
          canMake: 0,
          missingIngredients: missing,
        ));
      } else {
        needBuy.add(PrepRecommendationItem(
          dishId: d.id,
          dishName: d.name,
          imagePath: d.coverImage,
          isSignature: d.isSignature,
          prepStatus: d.prepStatus,
          bucket: 'need_buy',
          reason: '缺 ${missing.length} 样食材',
          canMake: 0,
          missingIngredients: missing,
        ));
      }
    }

    return PrepRecommendations(
      inventoryMode: mode,
      expiringPriority: expiringPriority,
      canMakeNow: canMakeNow,
      almostReady: almostReady,
      needBuy: needBuy,
    );
  }

  List<MergedProcurementItem> _demoComputeMergedNeeds(int kitchenId, {List<int>? orderIds}) {
    final activeOrders = _orders
        .where(
          (o) =>
              o.kitchenId == kitchenId &&
              (o.status == 'pending' || o.status == 'accepted') &&
              (orderIds == null || orderIds.contains(o.id)),
        )
        .toList();
    if (activeOrders.isEmpty) return const [];

    final ings = _ingredients.where((i) => i.kitchenId == kitchenId).toList();
    final ingById = {for (final i in ings) i.id: i};
    final recipes = _recipes.where((r) => r.kitchenId == kitchenId).toList();
    final kitchen = _kitchens.where((k) => k.id == kitchenId).firstOrNull;
    final mode = kitchen?.inventoryMode ?? 'exact';
    final freePool = {for (final i in ings) i.id: i.isExpired ? 0.0 : i.availableStock};

    final buckets = <String, ({int? ingId, String name, double? amount, String unit, Set<int> oids, Set<String> dishes})>{};
    final nameKeys = <String, Set<String>>{};

    for (final ord in activeOrders) {
      final needByIng = <int, double>{};
      final dishesByIng = <int, Set<String>>{};
      for (final item in ord.items) {
        if (item.dishId == null) continue;
        for (final r in recipes.where((x) => x.dishId == item.dishId)) {
          needByIng[r.ingredientId] = round1((needByIng[r.ingredientId] ?? 0) + r.amount * item.quantity);
          dishesByIng.putIfAbsent(r.ingredientId, () => <String>{}).add(item.dishName);
        }
      }
      needByIng.forEach((ingId, amt) {
        final ing = ingById[ingId];
        if (ing == null) return;
        double? shortAmt;
        if (mode == 'smart') {
          if (ing.stockStatus != 'out' && ing.stockStatus != 'low' && !ing.isExpired) return;
          shortAmt = null;
        } else if (mode == 'exact') {
          if (ord.status == 'accepted') {
            final res = _reservationsByOrder[ord.id]?[ingId] ?? 0.0;
            if (ord.orderDate.compareTo(todayDateString()) <= 0) return;
            shortAmt = round1(max(0.0, amt - res));
            if (shortAmt <= 0) return;
          } else {
            final avail = freePool[ingId] ?? 0.0;
            final used = round1(min(avail, amt));
            freePool[ingId] = round1(max(0.0, avail - used));
            shortAmt = round1(max(0.0, amt - used));
            if (shortAmt <= 0) return;
          }
        } else {
          return;
        }
        final normName = ing.name.trim().toLowerCase();
        final normUnit = ing.unit.trim().toLowerCase();
        final key = '$normName::${shortAmt == null ? 'qual' : normUnit}';
        nameKeys.putIfAbsent(normName, () => <String>{}).add(key);
        final prev = buckets[key];
        if (prev == null) {
          buckets[key] = (
            ingId: ing.id,
            name: ing.name,
            amount: shortAmt,
            unit: ing.unit,
            oids: {ord.id},
            dishes: dishesByIng[ingId] ?? <String>{},
          );
        } else {
          prev.oids.add(ord.id);
          prev.dishes.addAll(dishesByIng[ingId] ?? const <String>{});
          buckets[key] = (
            ingId: prev.ingId,
            name: prev.name,
            amount: (prev.amount != null && shortAmt != null) ? round1(prev.amount! + shortAmt) : prev.amount,
            unit: prev.unit,
            oids: prev.oids,
            dishes: prev.dishes,
          );
        }
      });
    }

    return buckets.entries.map((e) {
      final b = e.value;
      final unmerged = (nameKeys[b.name.trim().toLowerCase()]?.length ?? 1) > 1;
      return MergedProcurementItem(
        key: e.key,
        ingredientId: b.ingId,
        name: b.name,
        amount: b.amount,
        unit: b.unit,
        orderIds: b.oids.toList()..sort(),
        dishNames: b.dishes.toList(),
        unitUnmerged: unmerged,
      );
    }).toList();
  }

  @override
  Future<ShoppingListBundle> fetchShoppingList(int kitchenId) async {
    final kitchen = _kitchens.where((k) => k.id == kitchenId).firstOrNull;
    final mode = kitchen?.inventoryMode ?? 'exact';
    final activeCount = _orders
        .where((o) => o.kitchenId == kitchenId && (o.status == 'pending' || o.status == 'accepted'))
        .length;
    return ShoppingListBundle(
      inventoryMode: mode,
      activeOrderCount: activeCount,
      mergedOrderNeeds: _demoComputeMergedNeeds(kitchenId),
      items: _shoppingItems.where((s) => s.kitchenId == kitchenId).toList(),
    );
  }

  @override
  Future<ShoppingListBundle> generateShoppingList(int kitchenId, {List<int>? orderIds}) async {
    final merged = _demoComputeMergedNeeds(kitchenId, orderIds: orderIds);
    _shoppingItems.removeWhere((s) => s.kitchenId == kitchenId && s.sourceType == 'order' && !s.checked);
    for (final m in merged) {
      _shoppingItems.insert(
        0,
        ShoppingListItem(
          id: _nextId(),
          kitchenId: kitchenId,
          ingredientId: m.ingredientId,
          name: m.name,
          amount: m.amount,
          unit: m.unit,
          sourceType: 'order',
          sourceOrderIds: m.orderIds,
          note: [
            if (m.dishNames.isNotEmpty) '用于：${m.dishNames.join('、')}',
            if (m.unitUnmerged) '单位不同未强合并',
          ].join(' · '),
        ),
      );
    }
    _notify();
    return fetchShoppingList(kitchenId);
  }

  @override
  Future<ShoppingListItem> addShoppingListItem(
    int kitchenId, {
    required String name,
    double? amount,
    String unit = '',
    String note = '',
    int? ingredientId,
  }) async {
    final item = ShoppingListItem(
      id: _nextId(),
      kitchenId: kitchenId,
      ingredientId: ingredientId,
      name: name.trim(),
      amount: amount,
      unit: unit.trim(),
      sourceType: 'manual',
      note: note.trim(),
    );
    _shoppingItems.insert(0, item);
    _notify();
    return item;
  }

  @override
  Future<ShoppingListItem> updateShoppingListItem(
    int itemId, {
    bool? checked,
    double? amount,
    String? unit,
    String? note,
    bool restock = false,
  }) async {
    final idx = _shoppingItems.indexWhere((s) => s.id == itemId);
    if (idx < 0) throw Exception('shopping_item_not_found');
    final old = _shoppingItems[idx];
    final nextChecked = checked ?? old.checked;
    final updated = old.copyWith(
      checked: nextChecked,
      amount: amount,
      unit: unit,
      note: note,
    );
    _shoppingItems[idx] = updated;
    if (!old.checked && nextChecked && restock && old.ingredientId != null) {
      final iIdx = _ingredients.indexWhere((i) => i.id == old.ingredientId);
      if (iIdx >= 0) {
        final ing = _ingredients[iIdx];
        if (updated.amount != null && updated.amount! > 0) {
          final ns = round1(ing.stock + updated.amount!);
          _ingredients[iIdx] = ing.copyWith(stock: ns, stockStatus: 'in_stock');
        } else {
          _ingredients[iIdx] = ing.copyWith(stockStatus: 'in_stock');
        }
      }
    }
    _notify();
    return updated;
  }

  @override
  Future<void> deleteShoppingListItem(int itemId) async {
    _shoppingItems.removeWhere((s) => s.id == itemId);
    _notify();
  }

  @override
  Future<void> clearCheckedShoppingItems(int kitchenId) async {
    _shoppingItems.removeWhere((s) => s.kitchenId == kitchenId && s.checked);
    _notify();
  }

  // ---------- Phase 5: Independent Friends, Wishes, Treat Invitations & Dish Reactions (Demo) ----------

  bool _isBlockedDemo(String userId) => _blockedUsers.any((b) => b.userId == userId);

  @override
  Future<FriendsBundle> fetchFriends() async {
    return FriendsBundle(
      myFriendCode: 'TKME2026',
      friends: _friends.where((f) => f.status == 'accepted' && !_isBlockedDemo(f.friendUserId)).toList(),
      incomingRequests: _friends.where((f) => f.status == 'pending' && f.isIncoming).toList(),
      outgoingRequests: _friends.where((f) => f.status == 'pending' && !f.isIncoming).toList(),
      blockedUsers: List<BlockedUser>.from(_blockedUsers),
    );
  }

  @override
  Future<void> sendFriendRequest(String friendCode, {String note = ''}) async {
    final code = friendCode.trim().toUpperCase();
    if (code.isEmpty) throw Exception('friend_code_not_found');
    if (code == 'TKME2026') throw Exception('cannot_friend_self');
    if (_friends.any((f) => f.friendCode.toUpperCase() == code && f.status == 'accepted')) {
      throw Exception('already_friends');
    }
    _friends.insert(
      0,
      FriendRecord(
        id: _nextId(),
        friendUserId: 'demo-friend-$code',
        displayName: '新好友 $code',
        friendCode: code,
        status: 'accepted', // Instant demo acceptance for smooth preview
        note: note.trim(),
        isIncoming: false,
        createdAt: DateTime.now(),
      ),
    );
    _notify();
  }

  @override
  Future<void> respondFriendRequest(int friendshipId, {required bool accept}) async {
    final idx = _friends.indexWhere((f) => f.id == friendshipId);
    if (idx < 0) throw Exception('friend_request_not_found');
    if (accept) {
      final old = _friends[idx];
      _friends[idx] = FriendRecord(
        id: old.id,
        friendUserId: old.friendUserId,
        displayName: old.displayName,
        friendCode: old.friendCode,
        status: 'accepted',
        note: old.note,
        isIncoming: false,
        createdAt: old.createdAt,
      );
    } else {
      _friends.removeAt(idx);
    }
    _notify();
  }

  @override
  Future<void> removeFriend(int friendshipId) async {
    _friends.removeWhere((f) => f.id == friendshipId);
    _notify();
  }

  @override
  Future<void> blockUser(String targetUserId) async {
    final existing = _friends.where((f) => f.friendUserId == targetUserId).firstOrNull;
    _friends.removeWhere((f) => f.friendUserId == targetUserId);
    if (!_blockedUsers.any((b) => b.userId == targetUserId)) {
      _blockedUsers.insert(
        0,
        BlockedUser(
          userId: targetUserId,
          displayName: existing?.displayName ?? '已屏蔽用户',
          createdAt: DateTime.now(),
        ),
      );
    }
    _notify();
  }

  @override
  Future<void> unblockUser(String targetUserId) async {
    _blockedUsers.removeWhere((b) => b.userId == targetUserId);
    _notify();
  }

  @override
  Future<void> reportUser({
    String? targetUserId,
    int? kitchenId,
    required String reason,
    String detail = '',
  }) async {
    if (reason.trim().isEmpty) throw Exception('reason_required');
  }

  @override
  Future<VisitKitchensBundle> fetchVisitKitchens() async {
    final friendUserIds = _friends
        .where((f) => f.status == 'accepted' && !_isBlockedDemo(f.friendUserId))
        .map((f) => f.friendUserId)
        .toSet();
    final myKitchensAll = await fetchMyKitchens();
    final friendKitchens = _kitchens
        .where((k) => friendUserIds.contains(k.ownerId) && !_isBlockedDemo(k.ownerId))
        .map((k) {
          final m = _members.where((e) => e.kitchenId == k.id && e.userId == _user.id).firstOrNull;
          return k.copyWith(memberId: m?.id, role: m?.role, myNickname: m?.nickname, isOwner: false);
        })
        .toList();
    final fkIds = friendKitchens.map((k) => k.id).toSet();
    final joinedKitchens = myKitchensAll
        .where((k) => !k.isOwner && !fkIds.contains(k.id) && !_isBlockedDemo(k.ownerId))
        .toList();
    final myKitchens = myKitchensAll.where((k) => k.isOwner).toList();
    return VisitKitchensBundle(
      friendKitchens: friendKitchens,
      joinedKitchens: joinedKitchens,
      myKitchens: myKitchens,
    );
  }

  @override
  Future<List<SocialFeedEvent>> fetchSocialFeed() async {
    final events = <SocialFeedEvent>[];
    for (final inv in _treatInvitations.where((i) => i.status == 'sent' && !_isBlockedDemo(i.hostId))) {
      events.add(
        SocialFeedEvent(
          id: 'treat-${inv.id}',
          kind: 'treat_invite',
          kitchenId: inv.kitchenId,
          kitchenName: inv.kitchenName,
          actorName: inv.hostName,
          title: '${inv.hostName} 发来请客邀请：${inv.title}',
          subtitle: '${inv.mealDate} ${inv.mealTime} · ${inv.kitchenName}',
          createdAt: inv.createdAt,
        ),
      );
    }
    for (final w in _wishes.where((w) => !_isBlockedDemo(w.requesterId)).take(5)) {
      events.add(
        SocialFeedEvent(
          id: 'wish-${w.id}',
          kind: 'wish',
          kitchenId: w.kitchenId,
          kitchenName: w.kitchenName,
          dishId: w.dishId,
          actorName: w.requesterName,
          title: '${w.requesterName} 许愿想吃「${w.dishName}」',
          subtitle: '在「${w.kitchenName}」许愿池',
          createdAt: w.createdAt,
        ),
      );
    }
    for (final k in _kitchens.where((k) => !k.isOwner && !_isBlockedDemo(k.ownerId))) {
      final topDish = _dishes.where((d) => d.kitchenId == k.id && d.isPublic).firstOrNull;
      if (topDish != null) {
        events.add(
          SocialFeedEvent(
            id: 'dish-${topDish.id}',
            kind: 'new_dish',
            kitchenId: k.id,
            kitchenName: k.name,
            dishId: topDish.id,
            actorName: k.chefBio.isNotEmpty ? k.chefBio.split('·').first.trim() : k.name,
            title: '「${k.name}」推荐招牌菜《${topDish.name}》',
            subtitle: k.openStatusText,
            createdAt: topDish.createdAt ?? DateTime.now().subtract(const Duration(hours: 6)),
          ),
        );
      }
    }
    events.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return events.take(20).toList();
  }

  @override
  Future<List<DishWish>> fetchKitchenWishes(int kitchenId) async {
    return _wishes.where((w) => w.kitchenId == kitchenId).toList();
  }

  @override
  Future<DishWish> createDishWish(
    int kitchenId, {
    int? dishId,
    required String dishName,
    String note = '',
    String? preferredDate,
    String requesterName = '',
  }) async {
    final name = dishName.trim();
    if (name.isEmpty) throw Exception('wish_dish_required');
    final kitchen = _kitchens.where((k) => k.id == kitchenId).firstOrNull;
    final wish = DishWish(
      id: _nextId(),
      kitchenId: kitchenId,
      kitchenName: kitchen?.name ?? '',
      requesterId: _user.id,
      requesterName: requesterName.trim().isEmpty ? _user.displayName : requesterName.trim(),
      dishId: dishId,
      dishName: name,
      note: note.trim(),
      preferredDate: preferredDate,
      status: 'pending',
      createdAt: DateTime.now(),
    );
    _wishes.insert(0, wish);
    _notify();
    return wish;
  }

  @override
  Future<DishWish> respondDishWish(
    int wishId, {
    required String action,
    String reply = '',
    bool convertToDish = false,
    bool convertToReservation = false,
    String? orderDate,
    String? mealTimeStart,
  }) async {
    final idx = _wishes.indexWhere((w) => w.id == wishId);
    if (idx < 0) throw Exception('wish_not_found');
    final old = _wishes[idx];
    final nextStatus = action == 'accept' ? 'accepted' : (action == 'defer' ? 'deferred' : 'declined');
    int? createdDishId = old.createdDishId;
    int? createdOrderId = old.createdOrderId;

    if (action == 'accept' && convertToDish && old.dishId == null && createdDishId == null) {
      final created = await createDish(
        kitchenId: old.kitchenId,
        name: old.dishName,
        description: '来自 ${old.requesterName} 的许愿',
        tags: const ['许愿新作'],
        isPublic: false,
      );
      createdDishId = created.id;
    }
    if (action == 'accept' && convertToReservation && createdOrderId == null) {
      final targetDishId = old.dishId ?? createdDishId;
      final dishObj = _dishes.where((d) => d.id == targetDishId).firstOrNull ??
          Dish(id: targetDishId ?? 0, kitchenId: old.kitchenId, name: old.dishName);
      final ord = await createOrder(
        kitchenId: old.kitchenId,
        items: [CartEntry(dish: dishObj, count: 1)],
        dinerName: old.requesterName,
        note: '由许愿池转预约${reply.trim().isNotEmpty ? '：${reply.trim()}' : ''}',
        orderDate: orderDate ?? old.preferredDate ?? todayDateString(DateTime.now().add(const Duration(days: 1))),
        mealTimeType: 'point',
        mealTimeStart: mealTimeStart ?? '18:30',
      );
      createdOrderId = ord.id;
    }

    final updated = DishWish(
      id: old.id,
      kitchenId: old.kitchenId,
      kitchenName: old.kitchenName,
      requesterId: old.requesterId,
      requesterName: old.requesterName,
      dishId: old.dishId,
      dishName: old.dishName,
      note: old.note,
      preferredDate: old.preferredDate,
      status: nextStatus,
      chefReply: reply.trim(),
      createdDishId: createdDishId,
      createdOrderId: createdOrderId,
      createdAt: old.createdAt,
    );
    _wishes[idx] = updated;
    _notify();
    return updated;
  }

  @override
  Future<TreatInvitationsBundle> fetchTreatInvitations() async {
    return TreatInvitationsBundle(
      received: _treatInvitations
          .where((i) => i.inviteeId == _user.id && !_isBlockedDemo(i.hostId))
          .toList(),
      sent: _treatInvitations
          .where((i) => i.hostId == _user.id && (i.inviteeId == null || !_isBlockedDemo(i.inviteeId!)))
          .toList(),
    );
  }

  @override
  Future<TreatInvitation> createTreatInvitation(
    int kitchenId, {
    String? inviteeId,
    String inviteeName = '',
    required String title,
    String message = '',
    required String mealDate,
    String mealTime = '18:30',
    List<int> recommendedDishIds = const [],
  }) async {
    final kitchen = _kitchens.where((k) => k.id == kitchenId).firstOrNull;
    final dishNames = _dishes
        .where((d) => d.kitchenId == kitchenId && recommendedDishIds.contains(d.id))
        .map((d) => d.name)
        .toList();
    final inv = TreatInvitation(
      id: _nextId(),
      kitchenId: kitchenId,
      kitchenName: kitchen?.name ?? '',
      hostId: _user.id,
      hostName: _user.displayName,
      inviteeId: inviteeId,
      inviteeName: inviteeName.trim().isEmpty ? '好朋友' : inviteeName.trim(),
      code: 'INV${_randomCode().substring(0, 5)}',
      title: title.trim().isEmpty ? '请你来我家吃饭！' : title.trim(),
      message: message.trim(),
      mealDate: mealDate,
      mealTime: mealTime,
      recommendedDishIds: recommendedDishIds,
      recommendedDishNames: dishNames,
      status: 'sent',
      createdAt: DateTime.now(),
    );
    _treatInvitations.insert(0, inv);
    _notify();
    return inv;
  }

  @override
  Future<TreatInvitation> rsvpTreatInvitation(
    int invitationId, {
    required String status,
    String note = '',
  }) async {
    final idx = _treatInvitations.indexWhere((i) => i.id == invitationId);
    if (idx < 0) throw Exception('invitation_not_found');
    final old = _treatInvitations[idx];
    final updated = TreatInvitation(
      id: old.id,
      kitchenId: old.kitchenId,
      kitchenName: old.kitchenName,
      hostId: old.hostId,
      hostName: old.hostName,
      inviteeId: old.inviteeId ?? _user.id,
      inviteeName: old.inviteeName,
      code: old.code,
      title: old.title,
      message: old.message,
      mealDate: old.mealDate,
      mealTime: old.mealTime,
      recommendedDishIds: old.recommendedDishIds,
      recommendedDishNames: old.recommendedDishNames,
      status: status,
      rsvpNote: note.trim(),
      createdAt: old.createdAt,
    );
    _treatInvitations[idx] = updated;
    _notify();
    return updated;
  }

  @override
  Future<void> cancelTreatInvitation(int invitationId) async {
    final idx = _treatInvitations.indexWhere((i) => i.id == invitationId);
    if (idx < 0) return;
    final old = _treatInvitations[idx];
    _treatInvitations[idx] = TreatInvitation(
      id: old.id,
      kitchenId: old.kitchenId,
      kitchenName: old.kitchenName,
      hostId: old.hostId,
      hostName: old.hostName,
      inviteeId: old.inviteeId,
      inviteeName: old.inviteeName,
      code: old.code,
      title: old.title,
      message: old.message,
      mealDate: old.mealDate,
      mealTime: old.mealTime,
      recommendedDishIds: old.recommendedDishIds,
      recommendedDishNames: old.recommendedDishNames,
      status: 'cancelled',
      rsvpNote: old.rsvpNote,
      createdAt: old.createdAt,
    );
    _notify();
  }

  DishReactionSummary _buildDemoReactionSummary(int dishId) {
    final map = _dishReactions[dishId] ?? const <String, Set<String>>{};
    final counts = <String, int>{
      'like': map['like']?.length ?? 0,
      'favorite': map['favorite']?.length ?? 0,
      'yummy': map['yummy']?.length ?? 0,
      'want': map['want']?.length ?? 0,
    };
    final mine = <String>{
      for (final k in const ['like', 'favorite', 'yummy', 'want'])
        if (map[k]?.contains(_user.id) == true) k,
    };
    return DishReactionSummary(dishId: dishId, counts: counts, myReactions: mine);
  }

  @override
  Future<DishReactionSummary> fetchDishReactions(int dishId) async {
    return _buildDemoReactionSummary(dishId);
  }

  @override
  Future<DishReactionSummary> toggleDishReaction(int dishId, String kind) async {
    final map = _dishReactions.putIfAbsent(
      dishId,
      () => {
        'like': <String>{},
        'favorite': <String>{},
        'yummy': <String>{},
        'want': <String>{},
      },
    );
    final set = map.putIfAbsent(kind, () => <String>{});
    if (!set.remove(_user.id)) {
      set.add(_user.id);
    }
    _notify();
    return _buildDemoReactionSummary(dishId);
  }

  @override
  Future<List<Dish>> fetchFavoriteDishes() async {
    final favIds = _dishReactions.entries
        .where((e) => e.value['favorite']?.contains(_user.id) == true)
        .map((e) => e.key)
        .toSet();
    return _dishes.where((d) => favIds.contains(d.id)).toList();
  }

  // ---------- Phase 6: Multi-Person Meal Events (Demo) ----------

  MealEventDetail _buildDemoEventDetail(int eventId, {int reservedCount = 0, int shoppingAdded = 0}) {
    final ev = _mealEvents.firstWhere((e) => e.id == eventId, orElse: () => throw Exception('meal_event_not_found'));
    final parts = List<MealParticipant>.from(_mealParticipants[eventId] ?? const []);
    final voteMap = _mealVotes[eventId] ?? const <int, Set<String>>{};
    final cands = (_mealCandidates[eventId] ?? const <MealCandidateDish>[]).map((c) {
      final voters = voteMap[c.id] ?? const <String>{};
      return MealCandidateDish(
        id: c.id,
        eventId: c.eventId,
        dishId: c.dishId,
        dishName: c.dishName,
        suggestedBy: c.suggestedBy,
        suggestedByName: c.suggestedByName,
        note: c.note,
        voteCount: voters.length,
        myVoted: voters.contains(_user.id),
      );
    }).toList()
      ..sort((a, b) => b.voteCount != a.voteCount ? b.voteCount.compareTo(a.voteCount) : a.id.compareTo(b.id));
    return MealEventDetail(
      event: MealEvent(
        id: ev.id,
        kitchenId: ev.kitchenId,
        kitchenName: ev.kitchenName,
        hostId: ev.hostId,
        hostName: ev.hostName,
        code: ev.code,
        title: ev.title,
        description: ev.description,
        eventDate: ev.eventDate,
        eventTime: ev.eventTime,
        locationNote: ev.locationNote,
        status: ev.status,
        linkedOrderId: ev.linkedOrderId,
        participantCount: parts.where((p) => p.rsvpStatus != 'declined').length,
        createdAt: ev.createdAt,
      ),
      canManage: ev.hostId == _user.id,
      participants: parts,
      candidates: cands,
      menuItems: List<MealMenuItem>.from(_mealMenuItems[eventId] ?? const []),
      tasks: List<MealTask>.from(_mealTasks[eventId] ?? const []),
      reservedCount: reservedCount,
      shoppingAdded: shoppingAdded,
    );
  }

  @override
  Future<List<MealEvent>> fetchMealEvents() async {
    return _mealEvents.map((ev) => _buildDemoEventDetail(ev.id).event).toList();
  }

  @override
  Future<MealEventDetail> createMealEvent(
    int kitchenId, {
    required String title,
    String description = '',
    required String eventDate,
    String eventTime = '18:30',
    String locationNote = '',
    List<String> inviteFriendIds = const [],
    List<int> initialDishIds = const [],
  }) async {
    final cleanTitle = title.trim();
    if (cleanTitle.isEmpty) throw Exception('meal_event_title_required');
    final kitchen = _kitchens.where((k) => k.id == kitchenId).firstOrNull;
    final id = _nextId();
    final ev = MealEvent(
      id: id,
      kitchenId: kitchenId,
      kitchenName: kitchen?.name ?? '我的小馆',
      hostId: _user.id,
      hostName: _user.displayName,
      code: 'EVT${_randomCode().substring(0, 5)}',
      title: cleanTitle,
      description: description.trim(),
      eventDate: eventDate,
      eventTime: eventTime,
      locationNote: locationNote.trim(),
      status: initialDishIds.isNotEmpty ? 'voting' : 'planning',
      createdAt: DateTime.now(),
    );
    _mealEvents.insert(0, ev);
    _mealParticipants[id] = [
      MealParticipant(
        id: _nextId(),
        eventId: id,
        userId: _user.id,
        displayName: _user.displayName,
        role: 'host',
        rsvpStatus: 'going',
      ),
      for (final fid in inviteFriendIds)
        MealParticipant(
          id: _nextId(),
          eventId: id,
          userId: fid,
          displayName: _friends.where((f) => f.friendUserId == fid).firstOrNull?.displayName ?? '好友',
          role: 'guest',
          rsvpStatus: 'maybe',
        ),
    ];
    _mealCandidates[id] = [];
    _mealVotes[id] = {};
    for (final did in initialDishIds) {
      final d = _dishes.where((x) => x.id == did && x.kitchenId == kitchenId).firstOrNull;
      if (d != null) {
        final cid = _nextId();
        _mealCandidates[id]!.add(
          MealCandidateDish(
            id: cid,
            eventId: id,
            dishId: d.id,
            dishName: d.name,
            suggestedBy: _user.id,
            suggestedByName: _user.displayName,
          ),
        );
      }
    }
    _mealTasks[id] = [];
    _notify();
    return _buildDemoEventDetail(id);
  }

  @override
  Future<MealEventDetail> joinMealEventByCode(String code, {String displayName = ''}) async {
    final norm = code.trim().toUpperCase();
    final ev = _mealEvents.where((e) => e.code.toUpperCase() == norm).firstOrNull;
    if (ev == null) throw Exception('meal_event_not_found');
    if (ev.isCancelled) throw Exception('meal_event_cancelled');
    final list = _mealParticipants.putIfAbsent(ev.id, () => []);
    if (!list.any((p) => p.userId == _user.id)) {
      list.add(
        MealParticipant(
          id: _nextId(),
          eventId: ev.id,
          userId: _user.id,
          displayName: displayName.trim().isEmpty ? _user.displayName : displayName.trim(),
          role: 'guest',
          rsvpStatus: 'going',
        ),
      );
    }
    _notify();
    return _buildDemoEventDetail(ev.id);
  }

  @override
  Future<MealEventDetail> fetchMealEventDetail(int eventId) async {
    return _buildDemoEventDetail(eventId);
  }

  @override
  Future<void> updateMealEventRsvp(int eventId, {required String rsvpStatus, String dietaryNote = ''}) async {
    final list = _mealParticipants.putIfAbsent(eventId, () => []);
    final idx = list.indexWhere((p) => p.userId == _user.id);
    if (idx >= 0) {
      final old = list[idx];
      list[idx] = MealParticipant(
        id: old.id,
        eventId: eventId,
        userId: old.userId,
        displayName: old.displayName,
        role: old.role,
        rsvpStatus: rsvpStatus,
        dietaryNote: dietaryNote.trim(),
      );
    } else {
      list.add(
        MealParticipant(
          id: _nextId(),
          eventId: eventId,
          userId: _user.id,
          displayName: _user.displayName,
          rsvpStatus: rsvpStatus,
          dietaryNote: dietaryNote.trim(),
        ),
      );
    }
    _notify();
  }

  @override
  Future<MealCandidateDish> addMealCandidate(
    int eventId, {
    int? dishId,
    required String dishName,
    String note = '',
  }) async {
    final evIdx = _mealEvents.indexWhere((e) => e.id == eventId);
    if (evIdx < 0) throw Exception('meal_event_not_found');
    final ev = _mealEvents[evIdx];
    if (!ev.isOpenForVoting) throw Exception('meal_event_locked');
    final cid = _nextId();
    final cand = MealCandidateDish(
      id: cid,
      eventId: eventId,
      dishId: dishId,
      dishName: dishName.trim(),
      suggestedBy: _user.id,
      suggestedByName: _user.displayName,
      note: note.trim(),
      voteCount: 1,
      myVoted: true,
    );
    _mealCandidates.putIfAbsent(eventId, () => []).add(cand);
    _mealVotes.putIfAbsent(eventId, () => {})[cid] = {_user.id};
    if (ev.status == 'planning') {
      _mealEvents[evIdx] = MealEvent(
        id: ev.id,
        kitchenId: ev.kitchenId,
        kitchenName: ev.kitchenName,
        hostId: ev.hostId,
        hostName: ev.hostName,
        code: ev.code,
        title: ev.title,
        description: ev.description,
        eventDate: ev.eventDate,
        eventTime: ev.eventTime,
        locationNote: ev.locationNote,
        status: 'voting',
        linkedOrderId: ev.linkedOrderId,
        createdAt: ev.createdAt,
      );
    }
    _notify();
    return cand;
  }

  @override
  Future<void> removeMealCandidate(int eventId, int candidateId) async {
    _mealCandidates[eventId]?.removeWhere((c) => c.id == candidateId);
    _mealVotes[eventId]?.remove(candidateId);
    _notify();
  }

  @override
  Future<void> toggleMealCandidateVote(int eventId, int candidateId) async {
    final voters = _mealVotes.putIfAbsent(eventId, () => {}).putIfAbsent(candidateId, () => <String>{});
    if (!voters.remove(_user.id)) voters.add(_user.id);
    _notify();
  }

  @override
  Future<MealEventDetail> confirmMealEventMenu(int eventId, List<MealMenuItem> items) async {
    final idx = _mealEvents.indexWhere((e) => e.id == eventId);
    if (idx < 0) throw Exception('meal_event_not_found');
    final ev = _mealEvents[idx];
    if (ev.isConfirmed || ev.isCompleted) throw Exception('meal_event_already_confirmed');
    if (items.isEmpty) throw Exception('meal_menu_items_required');

    // Create linked order & reuse Phase 4 reservation/procurement logic
    final cartEntries = items
        .map(
          (m) => CartEntry(
            dish: _dishes.where((d) => d.id == m.dishId).firstOrNull ??
                Dish(id: m.dishId ?? 0, kitchenId: ev.kitchenId, name: m.dishName),
            count: m.portions,
          ),
        )
        .toList();
    final ord = await createOrder(
      kitchenId: ev.kitchenId,
      items: cartEntries,
      dinerName: '饭局·${ev.title}',
      note: '多人饭局最终菜单',
      orderDate: ev.eventDate,
      mealTimeType: 'point',
      mealTimeStart: ev.eventTime,
    );
    final acc = await acceptOrder(ord.id);

    _mealMenuItems[eventId] = items
        .map(
          (i) => MealMenuItem(
            id: _nextId(),
            eventId: eventId,
            dishId: i.dishId,
            dishName: i.dishName,
            portions: i.portions,
            assignedToName: i.assignedToName,
            note: i.note,
          ),
        )
        .toList();

    _mealEvents[idx] = MealEvent(
      id: ev.id,
      kitchenId: ev.kitchenId,
      kitchenName: ev.kitchenName,
      hostId: ev.hostId,
      hostName: ev.hostName,
      code: ev.code,
      title: ev.title,
      description: ev.description,
      eventDate: ev.eventDate,
      eventTime: ev.eventTime,
      locationNote: ev.locationNote,
      status: 'confirmed',
      linkedOrderId: ord.id,
      createdAt: ev.createdAt,
    );
    _notify();
    return _buildDemoEventDetail(
      eventId,
      reservedCount: acc.reservedCount,
      shoppingAdded: acc.shoppingAdded,
    );
  }

  @override
  Future<void> completeMealEvent(int eventId) async {
    final idx = _mealEvents.indexWhere((e) => e.id == eventId);
    if (idx < 0) throw Exception('meal_event_not_found');
    final ev = _mealEvents[idx];
    if (ev.isCompleted) return;
    if (ev.linkedOrderId != null) {
      try {
        await finishOrder(ev.linkedOrderId!);
      } catch (_) {}
    }
    _mealEvents[idx] = MealEvent(
      id: ev.id,
      kitchenId: ev.kitchenId,
      kitchenName: ev.kitchenName,
      hostId: ev.hostId,
      hostName: ev.hostName,
      code: ev.code,
      title: ev.title,
      description: ev.description,
      eventDate: ev.eventDate,
      eventTime: ev.eventTime,
      locationNote: ev.locationNote,
      status: 'completed',
      linkedOrderId: ev.linkedOrderId,
      createdAt: ev.createdAt,
    );
    _notify();
  }

  @override
  Future<void> cancelMealEvent(int eventId) async {
    final idx = _mealEvents.indexWhere((e) => e.id == eventId);
    if (idx < 0) throw Exception('meal_event_not_found');
    final ev = _mealEvents[idx];
    if (ev.linkedOrderId != null) {
      try {
        await releaseOrder(ev.linkedOrderId!, reason: '饭局已取消');
      } catch (_) {}
    }
    _mealEvents[idx] = MealEvent(
      id: ev.id,
      kitchenId: ev.kitchenId,
      kitchenName: ev.kitchenName,
      hostId: ev.hostId,
      hostName: ev.hostName,
      code: ev.code,
      title: ev.title,
      description: ev.description,
      eventDate: ev.eventDate,
      eventTime: ev.eventTime,
      locationNote: ev.locationNote,
      status: 'cancelled',
      linkedOrderId: ev.linkedOrderId,
      createdAt: ev.createdAt,
    );
    _notify();
  }

  @override
  Future<MealTask> addMealTask(
    int eventId, {
    required String kind,
    required String title,
    String detail = '',
    bool claimImmediately = false,
  }) async {
    final task = MealTask(
      id: _nextId(),
      eventId: eventId,
      kind: kind,
      title: title.trim(),
      detail: detail.trim(),
      assigneeId: claimImmediately ? _user.id : null,
      assigneeName: claimImmediately ? _user.displayName : '',
      status: claimImmediately ? 'claimed' : 'open',
      createdBy: _user.id,
    );
    _mealTasks.putIfAbsent(eventId, () => []).add(task);
    _notify();
    return task;
  }

  @override
  Future<void> claimMealTask(int eventId, int taskId, {bool unclaim = false}) async {
    final list = _mealTasks[eventId] ?? [];
    final idx = list.indexWhere((t) => t.id == taskId);
    if (idx < 0) return;
    final old = list[idx];
    list[idx] = MealTask(
      id: old.id,
      eventId: old.eventId,
      kind: old.kind,
      title: old.title,
      detail: old.detail,
      assigneeId: unclaim ? null : _user.id,
      assigneeName: unclaim ? '' : _user.displayName,
      status: unclaim ? 'open' : 'claimed',
      createdBy: old.createdBy,
    );
    _notify();
  }

  @override
  Future<void> toggleMealTaskDone(int eventId, int taskId) async {
    final list = _mealTasks[eventId] ?? [];
    final idx = list.indexWhere((t) => t.id == taskId);
    if (idx < 0) return;
    final old = list[idx];
    final next = old.status == 'done' ? (old.assigneeId != null ? 'claimed' : 'open') : 'done';
    list[idx] = MealTask(
      id: old.id,
      eventId: old.eventId,
      kind: old.kind,
      title: old.title,
      detail: old.detail,
      assigneeId: old.assigneeId,
      assigneeName: old.assigneeName,
      status: next,
      createdBy: old.createdBy,
    );
    _notify();
  }

  @override
  Future<void> deleteMealTask(int eventId, int taskId) async {
    _mealTasks[eventId]?.removeWhere((t) => t.id == taskId);
    _notify();
  }

  // ---------- Phase 7: Food Memoir & Dining Life Log ----------

  @override
  Future<String> uploadMemoryImage(Uint8List bytes, String filename) async {
    return _storeLocalImage(bytes, filename, 'demo-memory');
  }

  @override
  Future<List<MealMemory>> fetchMemories({
    int? kitchenId,
    int? dishId,
    String? participantId,
    String? month,
    String? year,
    String scope = 'all',
  }) async {
    final list = _memories.where((m) {
      if (scope == 'mine' && m.authorId != _user.id) return false;
      if (scope == 'shared' && m.authorId == _user.id) return false;
      if (kitchenId != null && m.kitchenId != kitchenId) return false;
      if (dishId != null && !m.dishes.any((d) => d.dishId == dishId)) return false;
      if (participantId != null &&
          participantId.isNotEmpty &&
          !m.participants.any((p) => p.userId == participantId)) {
        return false;
      }
      if (month != null && month.isNotEmpty && !m.memoryDate.startsWith(month)) return false;
      if (year != null && year.isNotEmpty && !m.memoryDate.startsWith(year)) return false;
      return true;
    }).toList();
    list.sort((a, b) => b.memoryDate.compareTo(a.memoryDate));
    return list;
  }

  @override
  Future<MealMemory> fetchMemoryDetail(int memoryId) async {
    final m = _memories.where((e) => e.id == memoryId).firstOrNull;
    if (m == null) throw Exception('memory_not_found');
    return m;
  }

  @override
  Future<MealMemory> createMemory({
    required String title,
    String story = '',
    String mood = '',
    required String memoryDate,
    int? kitchenId,
    String visibility = 'private',
    List<MemoryDishItem> dishes = const [],
    List<MemoryParticipant> participants = const [],
    List<String> photoPaths = const [],
  }) async {
    final cleanTitle = title.trim();
    if (cleanTitle.isEmpty) throw Exception('memory_title_required');
    final id = _nextId();
    final kitchen = kitchenId != null ? _kitchens.where((k) => k.id == kitchenId).firstOrNull : null;
    final now = DateTime.now();
    final fullParts = <MemoryParticipant>[
      MemoryParticipant(id: _nextId(), memoryId: id, userId: _user.id, displayName: _user.displayName, role: 'host'),
      ...participants.where((p) => p.userId != _user.id).map(
            (p) => MemoryParticipant(
              id: _nextId(),
              memoryId: id,
              userId: p.userId,
              displayName: p.displayName,
              role: p.role,
            ),
          ),
    ];
    final mem = MealMemory(
      id: id,
      authorId: _user.id,
      authorName: _user.displayName,
      kitchenId: kitchenId,
      kitchenName: kitchen?.name ?? '',
      title: cleanTitle,
      story: story.trim(),
      mood: mood.trim(),
      memoryDate: memoryDate,
      visibility: visibility,
      isAuthor: true,
      canContribute: true,
      dishes: dishes
          .map(
            (d) => MemoryDishItem(
              id: _nextId(),
              memoryId: id,
              dishId: d.dishId,
              dishName: d.dishName,
              rating: d.rating,
              note: d.note,
            ),
          )
          .toList(),
      participants: fullParts,
      photos: photoPaths
          .map(
            (p) => MemoryPhoto(
              id: _nextId(),
              memoryId: id,
              uploaderId: _user.id,
              uploaderName: _user.displayName,
              imagePath: p,
              createdAt: now,
            ),
          )
          .toList(),
      createdAt: now,
    );
    _memories.insert(0, mem);
    _notify();
    return mem;
  }

  @override
  Future<MemoryCaptureResult> captureMemoryFromOrder(
    int orderId, {
    String? title,
    String story = '',
    String mood = '',
    String visibility = 'private',
  }) async {
    final existing = _memories.where((m) => m.orderId == orderId).firstOrNull;
    if (existing != null) {
      return MemoryCaptureResult(memory: existing, alreadyExists: true);
    }
    final ord = _orders.where((o) => o.id == orderId).firstOrNull;
    if (ord == null) throw Exception('order_not_found');
    final kitchen = _kitchens.where((k) => k.id == ord.kitchenId).firstOrNull;
    final id = _nextId();
    final now = DateTime.now();
    final mem = MealMemory(
      id: id,
      authorId: _user.id,
      authorName: _user.displayName,
      kitchenId: ord.kitchenId,
      kitchenName: kitchen?.name ?? ord.kitchenName,
      orderId: orderId,
      title: (title ?? '').trim().isNotEmpty ? title!.trim() : '${kitchen?.name ?? '私房小馆'}的一顿饭',
      story: story.trim().isNotEmpty ? story.trim() : ord.note,
      mood: mood.trim().isNotEmpty ? mood.trim() : '暖胃',
      memoryDate: ord.orderDate.isNotEmpty ? ord.orderDate : todayDateString(),
      visibility: visibility,
      isAuthor: true,
      canContribute: true,
      dishes: ord.items
          .map((it) => MemoryDishItem(id: _nextId(), memoryId: id, dishId: it.dishId, dishName: it.dishName))
          .toList(),
      participants: [
        MemoryParticipant(id: _nextId(), memoryId: id, userId: _user.id, displayName: _user.displayName, role: 'host'),
        if (ord.dinerId != _user.id)
          MemoryParticipant(id: _nextId(), memoryId: id, userId: ord.dinerId, displayName: ord.dinerName, role: 'diner'),
      ],
      createdAt: now,
    );
    _memories.insert(0, mem);
    _notify();
    return MemoryCaptureResult(memory: mem, alreadyExists: false);
  }

  @override
  Future<MemoryCaptureResult> captureMemoryFromMealEvent(
    int eventId, {
    String? title,
    String story = '',
    String mood = '',
    String visibility = 'private',
  }) async {
    final existing = _memories.where((m) => m.mealEventId == eventId).firstOrNull;
    if (existing != null) {
      return MemoryCaptureResult(memory: existing, alreadyExists: true);
    }
    final detail = _buildDemoEventDetail(eventId);
    final ev = detail.event;
    final id = _nextId();
    final now = DateTime.now();
    final dishItems = detail.menuItems.isNotEmpty
        ? detail.menuItems
            .map((m) => MemoryDishItem(id: _nextId(), memoryId: id, dishId: m.dishId, dishName: m.dishName, note: m.note))
            .toList()
        : detail.candidates
            .map((c) => MemoryDishItem(id: _nextId(), memoryId: id, dishId: c.dishId, dishName: c.dishName, note: c.note))
            .toList();
    final mem = MealMemory(
      id: id,
      authorId: _user.id,
      authorName: _user.displayName,
      kitchenId: ev.kitchenId,
      kitchenName: ev.kitchenName,
      mealEventId: eventId,
      title: (title ?? '').trim().isNotEmpty ? title!.trim() : ev.title,
      story: story.trim().isNotEmpty ? story.trim() : ev.description,
      mood: mood.trim().isNotEmpty ? mood.trim() : '欢聚',
      memoryDate: ev.eventDate,
      visibility: visibility,
      isAuthor: true,
      canContribute: true,
      dishes: dishItems,
      participants: detail.participants
          .where((p) => p.rsvpStatus != 'declined')
          .map((p) => MemoryParticipant(
                id: _nextId(),
                memoryId: id,
                userId: p.userId,
                displayName: p.displayName,
                role: p.role == 'host' ? 'host' : 'diner',
              ))
          .toList(),
      createdAt: now,
    );
    _memories.insert(0, mem);
    _notify();
    return MemoryCaptureResult(memory: mem, alreadyExists: false);
  }

  @override
  Future<MealMemory> updateMemory(
    int memoryId, {
    String? title,
    String? story,
    String? mood,
    String? memoryDate,
    String? visibility,
  }) async {
    final idx = _memories.indexWhere((m) => m.id == memoryId);
    if (idx < 0) throw Exception('memory_not_found');
    final old = _memories[idx];
    final updated = MealMemory(
      id: old.id,
      authorId: old.authorId,
      authorName: old.authorName,
      kitchenId: old.kitchenId,
      kitchenName: old.kitchenName,
      orderId: old.orderId,
      mealEventId: old.mealEventId,
      title: title != null ? title.trim() : old.title,
      story: story != null ? story.trim() : old.story,
      mood: mood != null ? mood.trim() : old.mood,
      memoryDate: memoryDate ?? old.memoryDate,
      visibility: visibility ?? old.visibility,
      isAuthor: old.isAuthor,
      canContribute: old.canContribute,
      dishes: old.dishes,
      participants: old.participants,
      photos: old.photos,
      notes: old.notes,
      createdAt: old.createdAt,
    );
    _memories[idx] = updated;
    _notify();
    return updated;
  }

  @override
  Future<void> deleteMemory(int memoryId) async {
    _memories.removeWhere((m) => m.id == memoryId);
    _notify();
  }

  @override
  Future<MemoryPhoto> addMemoryPhoto(
    int memoryId, {
    required String imagePath,
    String caption = '',
    int? dishId,
  }) async {
    final idx = _memories.indexWhere((m) => m.id == memoryId);
    if (idx < 0) throw Exception('memory_not_found');
    final old = _memories[idx];
    final photo = MemoryPhoto(
      id: _nextId(),
      memoryId: memoryId,
      uploaderId: _user.id,
      uploaderName: _user.displayName,
      imagePath: imagePath,
      caption: caption.trim(),
      dishId: dishId,
      createdAt: DateTime.now(),
    );
    _memories[idx] = MealMemory(
      id: old.id,
      authorId: old.authorId,
      authorName: old.authorName,
      kitchenId: old.kitchenId,
      kitchenName: old.kitchenName,
      orderId: old.orderId,
      mealEventId: old.mealEventId,
      title: old.title,
      story: old.story,
      mood: old.mood,
      memoryDate: old.memoryDate,
      visibility: old.visibility,
      isAuthor: old.isAuthor,
      canContribute: old.canContribute,
      dishes: old.dishes,
      participants: old.participants,
      photos: [...old.photos, photo],
      notes: old.notes,
      createdAt: old.createdAt,
    );
    _notify();
    return photo;
  }

  @override
  Future<void> deleteMemoryPhoto(int memoryId, int photoId) async {
    final idx = _memories.indexWhere((m) => m.id == memoryId);
    if (idx < 0) return;
    final old = _memories[idx];
    _memories[idx] = MealMemory(
      id: old.id,
      authorId: old.authorId,
      authorName: old.authorName,
      kitchenId: old.kitchenId,
      kitchenName: old.kitchenName,
      orderId: old.orderId,
      mealEventId: old.mealEventId,
      title: old.title,
      story: old.story,
      mood: old.mood,
      memoryDate: old.memoryDate,
      visibility: old.visibility,
      isAuthor: old.isAuthor,
      canContribute: old.canContribute,
      dishes: old.dishes,
      participants: old.participants,
      photos: old.photos.where((p) => p.id != photoId).toList(),
      notes: old.notes,
      createdAt: old.createdAt,
    );
    _notify();
  }

  @override
  Future<MemoryNote> addMemoryNote(int memoryId, String content) async {
    final clean = content.trim();
    if (clean.isEmpty) throw Exception('note_content_required');
    final idx = _memories.indexWhere((m) => m.id == memoryId);
    if (idx < 0) throw Exception('memory_not_found');
    final old = _memories[idx];
    final note = MemoryNote(
      id: _nextId(),
      memoryId: memoryId,
      authorId: _user.id,
      authorName: _user.displayName,
      content: clean,
      createdAt: DateTime.now(),
    );
    _memories[idx] = MealMemory(
      id: old.id,
      authorId: old.authorId,
      authorName: old.authorName,
      kitchenId: old.kitchenId,
      kitchenName: old.kitchenName,
      orderId: old.orderId,
      mealEventId: old.mealEventId,
      title: old.title,
      story: old.story,
      mood: old.mood,
      memoryDate: old.memoryDate,
      visibility: old.visibility,
      isAuthor: old.isAuthor,
      canContribute: old.canContribute,
      dishes: old.dishes,
      participants: old.participants,
      photos: old.photos,
      notes: [...old.notes, note],
      createdAt: old.createdAt,
    );
    _notify();
    return note;
  }

  @override
  Future<void> deleteMemoryNote(int memoryId, int noteId) async {
    final idx = _memories.indexWhere((m) => m.id == memoryId);
    if (idx < 0) return;
    final old = _memories[idx];
    _memories[idx] = MealMemory(
      id: old.id,
      authorId: old.authorId,
      authorName: old.authorName,
      kitchenId: old.kitchenId,
      kitchenName: old.kitchenName,
      orderId: old.orderId,
      mealEventId: old.mealEventId,
      title: old.title,
      story: old.story,
      mood: old.mood,
      memoryDate: old.memoryDate,
      visibility: old.visibility,
      isAuthor: old.isAuthor,
      canContribute: old.canContribute,
      dishes: old.dishes,
      participants: old.participants,
      photos: old.photos,
      notes: old.notes.where((n) => n.id != noteId).toList(),
      createdAt: old.createdAt,
    );
    _notify();
  }

  @override
  Future<MemorySummary> fetchMemorySummary({required String year, String? month}) async {
    final prefix = (month != null && month.isNotEmpty) ? '$year-$month' : year;
    final matched = _memories.where((m) => m.memoryDate.startsWith(prefix)).toList();
    final dishMap = <String, MemoryCountRank>{};
    final compMap = <String, MemoryCountRank>{};
    final moodMap = <String, int>{};
    final kitchenMap = <int, MemoryCountRank>{};
    final days = <String>{};
    int photos = 0;
    int notes = 0;

    for (final m in matched) {
      days.add(m.memoryDate);
      photos += m.photos.length;
      notes += m.notes.length;
      if (m.mood.isNotEmpty) moodMap[m.mood] = (moodMap[m.mood] ?? 0) + 1;
      if (m.kitchenId != null && m.kitchenName.isNotEmpty) {
        final prev = kitchenMap[m.kitchenId!];
        kitchenMap[m.kitchenId!] = MemoryCountRank(
          id: m.kitchenId,
          name: m.kitchenName,
          count: (prev?.count ?? 0) + 1,
        );
      }
      for (final d in m.dishes) {
        final key = d.dishId != null ? 'id:${d.dishId}' : 'n:${d.dishName}';
        final prev = dishMap[key];
        dishMap[key] = MemoryCountRank(id: d.dishId, name: d.dishName, count: (prev?.count ?? 0) + 1);
      }
      for (final p in m.participants) {
        if (p.userId == _user.id) continue;
        final key = p.userId ?? p.displayName;
        final prev = compMap[key];
        compMap[key] = MemoryCountRank(userId: p.userId, name: p.displayName, count: (prev?.count ?? 0) + 1);
      }
    }

    final topDishes = dishMap.values.toList()..sort((a, b) => b.count.compareTo(a.count));
    final topCompanions = compMap.values.toList()..sort((a, b) => b.count.compareTo(a.count));
    final topMoods = moodMap.entries.map((e) => MemoryCountRank(name: e.key, count: e.value)).toList()
      ..sort((a, b) => b.count.compareTo(a.count));
    final kitchens = kitchenMap.values.toList()..sort((a, b) => b.count.compareTo(a.count));
    final sortedDays = days.toList()..sort();

    return MemorySummary(
      year: year,
      month: month,
      periodLabel: (month != null && month.isNotEmpty) ? '$year年${int.tryParse(month) ?? month}月' : '$year年度',
      totalMeals: matched.length,
      totalPhotos: photos,
      totalNotes: notes,
      uniqueDishesCount: dishMap.length,
      topDishes: topDishes.take(6).toList(),
      topCompanions: topCompanions.take(6).toList(),
      topMoods: topMoods.take(5).toList(),
      kitchenBreakdown: kitchens,
      activeDays: sortedDays,
    );
  }

  @override
  Future<DishStoryBundle> fetchDishStory(int dishId) async {
    final dish = _dishes.where((d) => d.id == dishId).firstOrNull;
    if (dish == null) return DishStoryBundle(dishId: dishId, dishName: '');
    final cookedOrders = _orders
        .where((o) => o.status == 'done' && o.items.any((it) => it.dishId == dishId))
        .toList();
    final ratings = _ratings.where((r) => r.dishId == dishId).toList();
    final avgRating = ratings.isEmpty
        ? 0.0
        : double.parse((ratings.fold<int>(0, (s, r) => s + r.score) / ratings.length).toStringAsFixed(1));
    final mems = _memories.where((m) => m.dishes.any((d) => d.dishId == dishId)).toList()
      ..sort((a, b) => b.memoryDate.compareTo(a.memoryDate));
    final photos = <String>[];
    final history = mems.map((m) {
      final md = m.dishes.where((d) => d.dishId == dishId).firstOrNull;
      final ps = m.photos.where((p) => p.dishId == null || p.dishId == dishId).map((p) => p.imagePath).toList();
      for (final p in ps) {
        if (!photos.contains(p)) photos.add(p);
      }
      return DishHistoryEntry(
        memoryId: m.id,
        title: m.title,
        memoryDate: m.memoryDate,
        mood: m.mood,
        story: m.story,
        dishNote: md?.note ?? '',
        dishRating: md?.rating,
        participantNames: m.participants.map((p) => p.displayName).toList(),
        photoPaths: ps,
        visibility: m.visibility,
      );
    }).toList();

    return DishStoryBundle(
      dishId: dish.id,
      dishName: dish.name,
      story: dish.story,
      cookedOrderCount: cookedOrders.length,
      memoryCount: mems.length,
      avgRating: avgRating,
      ratingCount: ratings.length,
      lastCookedDate: mems.isNotEmpty ? mems.first.memoryDate : null,
      photoPaths: photos,
      history: history,
    );
  }

  @override
  Future<String> updateDishStory(int dishId, String story) async {
    final idx = _dishes.indexWhere((d) => d.id == dishId);
    if (idx < 0) throw Exception('not_found');
    final clean = story.trim();
    _dishes[idx] = _dishes[idx].copyWith(story: clean);
    _notify();
    return clean;
  }

  // ---------- Phase 8: Entitlements, Theme Engine & Privacy-Safe Analytics ----------

  @override
  Future<EntitlementBundle> fetchEntitlement() async {
    return EntitlementBundle(
      entitlement: _entitlement,
      products: _kDemoProducts,
      billingSandboxEnabled: true,
    );
  }

  @override
  Future<UserEntitlement> verifyPurchaseReceipt({
    required String platform,
    required String productId,
    required String transactionId,
    String receiptData = '',
  }) async {
    final prod = _kDemoProducts.where((p) => p.productId == productId).firstOrNull;
    if (prod == null) throw Exception('invalid_product_id');
    if (platform != 'sandbox_dev') {
      throw Exception('billing_provider_not_configured');
    }
    _entitlement = UserEntitlement(
      plan: prod.plan,
      isPlus: true,
      status: 'active',
      provider: 'sandbox_dev',
      expiresAt: DateTime.now().add(Duration(days: prod.durationDays)),
      aiDailyQuota: 200,
      unlockedThemeIds: const [
        'retro_bistro',
        'warm_wood',
        'olive_garden',
        'healing_journal',
        'midnight_izakaya',
        'french_patisserie',
      ],
    );
    _notify();
    return _entitlement;
  }

  @override
  Future<UserEntitlement> restorePurchases() async => _entitlement;

  @override
  Future<void> trackAnalyticsEvent(
    String eventName, {
    Map<String, dynamic> properties = const {},
    String platform = 'ios',
  }) async {
    _analyticsFunnel[eventName] = (_analyticsFunnel[eventName] ?? 0) + 1;
  }

  @override
  Future<Map<String, int>> fetchMyAnalyticsFunnel() async => Map<String, int>.from(_analyticsFunnel);

  List<String> _cleanRules(List<String> rules) {
    final seen = <String>{};
    final out = <String>[];
    for (final raw in rules) {
      final clean = raw.trim();
      if (clean.isEmpty) continue;
      if (seen.add(clean.toLowerCase())) {
        out.add(clean.length > 24 ? clean.substring(0, 24) : clean);
      }
      if (out.length >= 12) break;
    }
    return out;
  }

  @override
  Future<List<KitchenHouseholdProfile>> fetchHouseholdProfiles(int kitchenId) async {
    return _householdProfiles.where((p) => p.kitchenId == kitchenId).toList()
      ..sort((a, b) {
        if (a.isNonApp != b.isNonApp) return a.isNonApp ? 1 : -1;
        return a.id.compareTo(b.id);
      });
  }

  @override
  Future<KitchenHouseholdProfile> saveHouseholdProfile(
    int kitchenId, {
    int? memberId,
    String? name,
    String relationLabel = '',
    List<String> foodRules = const [],
    String note = '',
  }) async {
    final now = DateTime.now();
    final cleanedRules = _cleanRules(foodRules);
    final cleanRel = relationLabel.trim();
    final cleanNote = note.trim();

    if (memberId != null) {
      final member = _members.where((m) => m.id == memberId && m.kitchenId == kitchenId).firstOrNull;
      if (member == null) throw Exception('成员不存在');
      final cleanName = (name ?? member.displayName).trim();
      final idx = _householdProfiles.indexWhere(
        (p) => p.kitchenId == kitchenId && p.memberId == memberId,
      );
      if (idx >= 0) {
        final prev = _householdProfiles[idx];
        final updated = KitchenHouseholdProfile(
          id: prev.id,
          kitchenId: kitchenId,
          memberId: memberId,
          name: cleanName.isNotEmpty ? cleanName : prev.name,
          relationLabel: cleanRel,
          isNonApp: false,
          foodRules: cleanedRules,
          note: cleanNote,
          createdBy: prev.createdBy,
          createdAt: prev.createdAt,
          updatedAt: now,
        );
        _householdProfiles[idx] = updated;
        _notify();
        return updated;
      }
      final created = KitchenHouseholdProfile(
        id: _nextId(),
        kitchenId: kitchenId,
        memberId: memberId,
        name: cleanName.isNotEmpty ? cleanName : member.displayName,
        relationLabel: cleanRel,
        isNonApp: false,
        foodRules: cleanedRules,
        note: cleanNote,
        createdBy: _meId,
        createdAt: now,
        updatedAt: now,
      );
      _householdProfiles.add(created);
      _notify();
      return created;
    }

    final cleanName = (name ?? '').trim();
    if (cleanName.isEmpty) throw Exception('请填写称呼');
    final created = KitchenHouseholdProfile(
      id: _nextId(),
      kitchenId: kitchenId,
      name: cleanName,
      relationLabel: cleanRel,
      isNonApp: true,
      foodRules: cleanedRules,
      note: cleanNote,
      createdBy: _meId,
      createdAt: now,
      updatedAt: now,
    );
    _householdProfiles.add(created);
    _notify();
    return created;
  }

  @override
  Future<KitchenHouseholdProfile> updateHouseholdProfile(
    int profileId, {
    String? name,
    String? relationLabel,
    List<String>? foodRules,
    String? note,
  }) async {
    final idx = _householdProfiles.indexWhere((p) => p.id == profileId);
    if (idx < 0) throw Exception('档案不存在');
    final prev = _householdProfiles[idx];
    final nextName = name != null ? name.trim() : prev.name;
    if (nextName.isEmpty) throw Exception('请填写称呼');
    final updated = KitchenHouseholdProfile(
      id: prev.id,
      kitchenId: prev.kitchenId,
      memberId: prev.memberId,
      name: nextName,
      relationLabel: relationLabel != null ? relationLabel.trim() : prev.relationLabel,
      isNonApp: prev.isNonApp,
      foodRules: foodRules != null ? _cleanRules(foodRules) : prev.foodRules,
      note: note != null ? note.trim() : prev.note,
      createdBy: prev.createdBy,
      createdAt: prev.createdAt,
      updatedAt: DateTime.now(),
    );
    _householdProfiles[idx] = updated;
    _notify();
    return updated;
  }

  @override
  Future<void> deleteHouseholdProfile(int profileId) async {
    _householdProfiles.removeWhere((p) => p.id == profileId);
    _notify();
  }

  @override
  Future<void> registerPushToken(
    String token, {
    String platform = 'ios',
    String environment = 'production',
  }) async {}

  @override
  Future<void> unregisterPushToken({String? token}) async {}
}
