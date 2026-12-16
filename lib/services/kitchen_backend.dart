import 'dart:typed_data';
import '../models/models.dart';

/// Abstract backend interface for Tablejo.
///
/// Decouples UI & state management from any specific cloud provider:
/// - CloudflareKitchenBackend: Workers + D1 + R2 for the iOS app and H5 guests
/// - [LocalDemoKitchenBackend]: Zero-config interactive demo backend
/// - SupabaseKitchenBackend: legacy adapter, not selected at startup.
abstract class KitchenBackend {
  String get backendName;
  bool get isCloud;

  AppUser? get currentUser;

  Future<AppUser?> restoreSession();
  Future<AppUser> signInWithPassword(String email, String password);
  Future<void> sendSignupVerificationCode(String email);
  Future<AppUser> signUpWithPassword(
    String email,
    String password, {
    String? displayName,
    String? verificationCode,
  });
  Future<AppUser> signInWithApple({
    required String identityToken,
    String? displayName,
    String? email,
  });
  Future<AppUser> signInWithGoogle({
    required String idToken,
    String? displayName,
    String? email,
  });
  Future<void> signOut();
  Future<void> deleteAccount();

  // Optional Realtime subscription hook
  void subscribeLiveUpdates(void Function() onChanged);
  void unsubscribeLiveUpdates();

  // Kitchens
  Future<List<Kitchen>> fetchMyKitchens();
  Future<Kitchen?> fetchKitchen(int kitchenId);
  Future<List<Kitchen>> searchKitchens({String keyword = ''});
  Future<Map<int, int>> countPublicDishes(List<int> kitchenIds);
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
  });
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
  });
  Future<Kitchen> updateKitchenStatus(
    int kitchenId, {
    required String openStatus,
    String? bookingHours,
  });
  Future<Kitchen> updateKitchenInventoryMode(int kitchenId, String inventoryMode);
  Future<void> deleteKitchen(int kitchenId);

  // Invites & Members
  Future<KitchenInvite> getKitchenInvite(int kitchenId);
  Future<KitchenInvite> resetKitchenInvite(int kitchenId);
  Future<List<KitchenInviteLink>> fetchKitchenInvites(int kitchenId);
  Future<KitchenInviteLink> createKitchenInvite(
    int kitchenId, {
    String role = 'guest',
    String label = '',
    int? expiresInDays,
    int? maxUses,
  });
  Future<void> revokeKitchenInvite(int inviteId);
  Future<Kitchen> joinKitchenByCode(String code, {String nickname = ''});
  Future<List<KitchenMember>> fetchMembers(int kitchenId);
  Future<KitchenMember> updateMemberNickname(int memberId, String nickname);
  Future<KitchenMember> updateMemberRole(int memberId, String role);
  Future<void> removeMember(int memberId);

  // Derived dish availability (safe for guests without exposing raw pantry inventory)
  Future<Map<int, DishAvailability>> fetchKitchenAvailability(int kitchenId);

  // Categories
  Future<List<Category>> fetchCategories(int kitchenId, {bool publicOnly = false});
  Future<Category> createCategory(int kitchenId, String name, {bool isPublic = true});
  Future<Category> updateCategory(int categoryId, {String? name, bool? isPublic});
  Future<void> deleteCategory(int categoryId);

  // Dishes & Tags
  Future<List<Dish>> fetchDishes(
    int kitchenId, {
    bool publicOnly = false,
    List<String> tags = const [],
    String tagMode = 'all',
  });
  Future<Dish?> fetchDish(int dishId);
  Future<List<Dish>> searchDishes({
    String keyword = '',
    int? kitchenId,
    List<String> tags = const [],
    String tagMode = 'all',
  });
  Future<List<TagCount>> listKitchenTags({int kitchenId = 0});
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
  });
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
  });
  Future<void> deleteDish(int dishId);
  Future<void> reorderKitchenItems(int kitchenId, String kind, List<int> ids, List<int> expectedIds);

  // Images
  Future<String> uploadDishImage(Uint8List bytes, String filename);
  Future<String> uploadKitchenCover(Uint8List bytes, String filename);
  Future<Map<String, String>> signImageUrls(List<String> paths);

  // Ingredients & Recipes
  Future<List<Ingredient>> fetchIngredients(int kitchenId);
  Future<Ingredient> createIngredient({
    required int kitchenId,
    required String name,
    required String unit,
    required double initialStock,
    double alertThreshold = 0,
    DateTime? expiresAt,
  });
  Future<Ingredient> updateIngredient(
    int ingredientId, {
    required String name,
    required String unit,
    required double alertThreshold,
    DateTime? expiresAt,
    bool clearExpiresAt = false,
  });
  Future<void> deleteIngredient(int ingredientId);
  Future<double> adjustStock({
    required int ingredientId,
    required String mode, // 'delta' | 'recount'
    required double value,
    double? expectedStock,
    String reason = '',
    String? requestId,
  });
  Future<List<StockLog>> fetchStockLogs(int ingredientId);
  Future<List<DishIngredient>> fetchRecipes({int? kitchenId, int? dishId});
  Future<void> replaceDishIngredients(int dishId, int kitchenId, List<DishIngredient> rows);

  // Orders
  Future<KitchenOrder> createOrder({
    required int kitchenId,
    required List<CartEntry> items,
    required String dinerName,
    String note = '',
    required String orderDate,
    required String mealTimeType,
    String? mealTimeStart,
    String? mealTimeEnd,
  });
  Future<List<KitchenOrder>> fetchMyOrders();
  Future<List<KitchenOrder>> fetchReceivedOrders(List<int> kitchenIds);
  Future<KitchenOrder?> fetchOrder(int orderId);
  Future<void> ackOrder(int orderId);
  Future<AcceptOrderResult> acceptOrder(int orderId);
  Future<void> finishOrder(int orderId);
  Future<void> rejectOrder(int orderId, {String reason = ''});
  Future<void> cancelOrder(int orderId);

  // Shortage Alerts & Notifications & Badges
  Future<void> reportShortage({
    required int kitchenId,
    required String dinerName,
    required List<DishShortageDetail> problems,
  });
  Future<List<ShortageAlert>> fetchShortageAlerts({int? kitchenId});
  Future<void> markShortageAlertsRead(List<int> ids);
  Future<Map<int, KitchenBadge>> fetchKitchenBadges(List<int> kitchenIds);
  Future<List<AppNotification>> fetchUnreadNotifications();
  Future<void> markNotificationsRead({List<int>? ids});

  // Ratings & Statistics
  Future<DishRating> submitDishRating({
    required int kitchenId,
    required int dishId,
    int? orderId,
    required int score,
    String comment = '',
    String raterName = '',
  });
  Future<List<DishRating>> fetchDishRatings({
    int? kitchenId,
    int? dishId,
    int? orderId,
  });
  Future<List<DishStats>> fetchDishStats({int? kitchenId});
  Future<List<KitchenRatingSummary>> fetchAllKitchenStats();

  // Phase 3: AI Quick Menu Creation (Staging Drafts + Explicit Confirmation)
  Future<AiServiceStatus> fetchAiStatus();
  Future<AiGenerationResponse> generateAiTextMenu(
    int kitchenId, {
    required String prompt,
    int maxDishes = 15,
  });
  Future<AiGenerationResponse> recognizeAiPhotos(
    int kitchenId, {
    List<String> imagePaths = const [],
    String hint = '',
    String mode = 'photo', // 'photo' | 'batch_photo' | 'recipe_extract'
    String recipeText = '',
  });
  Future<List<AiMenuBatch>> fetchAiDraftBatches(int kitchenId);
  Future<void> discardAiBatch(int kitchenId, int batchId);
  Future<AiConfirmResult> confirmAiBatch(
    int kitchenId,
    int batchId,
    List<AiDraftConfirmItem> drafts,
  );

  // Phase 4: Three Inventory Modes, Prep Recommendations & Multi-Order Procurement
  Future<Dish> updateDishPrepStatus(int dishId, String prepStatus);
  Future<Ingredient> updateIngredientStatus(int ingredientId, String stockStatus);
  Future<void> releaseOrder(int orderId, {String reason = ''});
  Future<PrepRecommendations> fetchPrepRecommendations(int kitchenId);
  Future<ShoppingListBundle> fetchShoppingList(int kitchenId);
  Future<ShoppingListBundle> generateShoppingList(int kitchenId, {List<int>? orderIds});
  Future<ShoppingListItem> addShoppingListItem(
    int kitchenId, {
    required String name,
    double? amount,
    String unit = '',
    String note = '',
    int? ingredientId,
  });
  Future<ShoppingListItem> updateShoppingListItem(
    int itemId, {
    bool? checked,
    double? amount,
    String? unit,
    String? note,
    bool restock = false,
  });
  Future<void> deleteShoppingListItem(int itemId);
  Future<void> clearCheckedShoppingItems(int kitchenId);

  // Phase 5: Independent Friends, Visit Kitchens, Wishes, Treat Invitations & Dish Reactions
  Future<FriendsBundle> fetchFriends();
  Future<void> sendFriendRequest(String friendCode, {String note = ''});
  Future<void> respondFriendRequest(int friendshipId, {required bool accept});
  Future<void> removeFriend(int friendshipId);
  Future<void> blockUser(String targetUserId);
  Future<void> unblockUser(String targetUserId);
  Future<void> reportUser({
    String? targetUserId,
    int? kitchenId,
    required String reason,
    String detail = '',
  });
  Future<VisitKitchensBundle> fetchVisitKitchens();
  Future<List<SocialFeedEvent>> fetchSocialFeed();
  Future<List<DishWish>> fetchKitchenWishes(int kitchenId);
  Future<DishWish> createDishWish(
    int kitchenId, {
    int? dishId,
    required String dishName,
    String note = '',
    String? preferredDate,
    String requesterName = '',
  });
  Future<DishWish> respondDishWish(
    int wishId, {
    required String action, // 'accept' | 'defer' | 'decline'
    String reply = '',
    bool convertToDish = false,
    bool convertToReservation = false,
    String? orderDate,
    String? mealTimeStart,
  });
  Future<TreatInvitationsBundle> fetchTreatInvitations();
  Future<TreatInvitation> createTreatInvitation(
    int kitchenId, {
    String? inviteeId,
    String inviteeName = '',
    required String title,
    String message = '',
    required String mealDate,
    String mealTime = '18:30',
    List<int> recommendedDishIds = const [],
  });
  Future<TreatInvitation> rsvpTreatInvitation(
    int invitationId, {
    required String status, // 'accepted' | 'declined'
    String note = '',
  });
  Future<void> cancelTreatInvitation(int invitationId);
  Future<DishReactionSummary> fetchDishReactions(int dishId);
  Future<DishReactionSummary> toggleDishReaction(int dishId, String kind);
  Future<List<Dish>> fetchFavoriteDishes();

  // Phase 6: Multi-Person Meal Events & Collaborative Dining
  Future<List<MealEvent>> fetchMealEvents();
  Future<MealEventDetail> createMealEvent(
    int kitchenId, {
    required String title,
    String description = '',
    required String eventDate,
    String eventTime = '18:30',
    String locationNote = '',
    List<String> inviteFriendIds = const [],
    List<int> initialDishIds = const [],
  });
  Future<MealEventDetail> joinMealEventByCode(String code, {String displayName = ''});
  Future<MealEventDetail> fetchMealEventDetail(int eventId);
  Future<void> updateMealEventRsvp(int eventId, {required String rsvpStatus, String dietaryNote = ''});
  Future<MealCandidateDish> addMealCandidate(
    int eventId, {
    int? dishId,
    required String dishName,
    String note = '',
  });
  Future<void> removeMealCandidate(int eventId, int candidateId);
  Future<void> toggleMealCandidateVote(int eventId, int candidateId);
  Future<MealEventDetail> confirmMealEventMenu(int eventId, List<MealMenuItem> items);
  Future<void> completeMealEvent(int eventId);
  Future<void> cancelMealEvent(int eventId);
  Future<MealTask> addMealTask(
    int eventId, {
    required String kind,
    required String title,
    String detail = '',
    bool claimImmediately = false,
  });
  Future<void> claimMealTask(int eventId, int taskId, {bool unclaim = false});
  Future<void> toggleMealTaskDone(int eventId, int taskId);
  Future<void> deleteMealTask(int eventId, int taskId);

  // Phase 7: Food Memoir & Dining Life Log
  Future<String> uploadMemoryImage(Uint8List bytes, String filename);
  Future<List<MealMemory>> fetchMemories({
    int? kitchenId,
    int? dishId,
    String? participantId,
    String? month,
    String? year,
    String scope = 'all',
  });
  Future<MealMemory> fetchMemoryDetail(int memoryId);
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
  });
  Future<MemoryCaptureResult> captureMemoryFromOrder(
    int orderId, {
    String? title,
    String story = '',
    String mood = '',
    String visibility = 'private',
  });
  Future<MemoryCaptureResult> captureMemoryFromMealEvent(
    int eventId, {
    String? title,
    String story = '',
    String mood = '',
    String visibility = 'private',
  });
  Future<MealMemory> updateMemory(
    int memoryId, {
    String? title,
    String? story,
    String? mood,
    String? memoryDate,
    String? visibility,
  });
  Future<void> deleteMemory(int memoryId);
  Future<MemoryPhoto> addMemoryPhoto(
    int memoryId, {
    required String imagePath,
    String caption = '',
    int? dishId,
  });
  Future<void> deleteMemoryPhoto(int memoryId, int photoId);
  Future<MemoryNote> addMemoryNote(int memoryId, String content);
  Future<void> deleteMemoryNote(int memoryId, int noteId);
  Future<MemorySummary> fetchMemorySummary({required String year, String? month});
  Future<DishStoryBundle> fetchDishStory(int dishId);
  Future<String> updateDishStory(int dishId, String story);

  // Phase 8: Entitlements, Theme Engine & Privacy-Safe Funnel Telemetry
  Future<EntitlementBundle> fetchEntitlement();
  Future<UserEntitlement> verifyPurchaseReceipt({
    required String platform,
    required String productId,
    required String transactionId,
    String receiptData = '',
  });
  Future<UserEntitlement> restorePurchases();
  Future<void> trackAnalyticsEvent(
    String eventName, {
    Map<String, dynamic> properties = const {},
    String platform = 'ios',
  });
  Future<Map<String, int>> fetchMyAnalyticsFunnel();

  // ---------- Household Non-App Diners & Dietary Rules ----------
  Future<List<KitchenHouseholdProfile>> fetchHouseholdProfiles(int kitchenId);
  Future<KitchenHouseholdProfile> saveHouseholdProfile(
    int kitchenId, {
    int? memberId,
    String? name,
    String relationLabel = '',
    List<String> foodRules = const [],
    String note = '',
  });
  Future<KitchenHouseholdProfile> updateHouseholdProfile(
    int profileId, {
    String? name,
    String? relationLabel,
    List<String>? foodRules,
    String? note,
  });
  Future<void> deleteHouseholdProfile(int profileId);

  /// Push token registration (APNs / WeChat prep).
  Future<void> registerPushToken(
    String token, {
    String platform = 'ios',
    String environment = 'production',
  }) async {}

  Future<void> unregisterPushToken({String? token}) async {}

  /// Demo-only helper to simulate a friend placing an order to your kitchen.
  Future<KitchenOrder?> simulateFriendOrder() async => null;
}
