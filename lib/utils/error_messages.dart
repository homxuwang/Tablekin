import 'dart:async';

const Map<String, String> _rpcErrors = {
  'sort_kind_invalid': '排序类型不正确，请重新进入',
  'sort_items_invalid': '排序项目有变化，请刷新列表后重试',
  'sort_conflict': '其他成员已调整顺序或增删项目，请刷新后重新排序',
  'not_signed_in': '请先登录后再操作',
  'kitchen_not_found': '这个厨房不存在',
  'kitchen_not_visible': '这是私密厨房，需要邀请码才能查看',
  'reservation_time_required': '小馆仅接受预约，请指定就餐时间',
  'kitchen_closed': '小馆目前暂时打烊，等主厨开张再来点菜吧',
  'invalid_open_status': '营业状态参数无效',
  'kitchen_name_required': '请输入厨房名称',
  'kitchen_name_too_long': '厨房名称不能超过 30 个字',
  'order_items_required': '请先选择菜品',
  'order_too_many_items': '单次选择过多，请分两次发送',
  'order_item_invalid': '包含无效菜品，请返回菜单重试',
  'dish_not_in_kitchen': '菜品不属于当前厨房，请返回菜单重试',
  'quantity_invalid': '份数格式不正确',
  'order_state_changed': '订单已被处理，请刷新查看',
  'order_not_found': '找不到这条点单，可能已被撤回',
  'not_kitchen_member': '无权操作该厨房',
  'order_not_pending': '状态已变更，请刷新查看',
  'order_already_accepted': '对方已经开始做，无法撤回',
  'order_not_accepted': '尚未开始制作，无法标记已做好',
  'order_not_cancelable': '当前状态无法撤回',
  'diner_only': '只有发起点单的人可以撤回',
  'meal_time_invalid': '时间格式不正确，请重新选择',
  'ingredient_missing': '部分关联食材已被删除',
  'kitchen_not_owner': '只有厨房创建人可以执行此操作',
  'not_kitchen_owner': '只有厨房创建人可以执行此操作',
  'ingredient_not_found': '该食材不存在或已删除，请刷新',
  'order_date_past': '日期不能早于今天',
  'order_date_invalid': '请选择有效日期（最多预约 365 天内）',
  'asap_requires_today': '「尽快」仅适用于今天，其他日期请选择具体时间',
  'value_invalid': '请输入有效数字',
  'mode_invalid': '操作类型无效，请重试',
  'expected_stock_required': '请先刷新查看当前余量',
  'no_change': '余量未发生变化',
  'stock_negative': '余量不能为负数',
  'stock_too_large': '数值过大，请分次记录',
  'request_id_reused': '请勿重复提交',
  'invite_code_conflict': '邀请码生成冲突，请重试',
  'invite_code_not_found': '邀请码无效或已失效',
  'invite_revoked': '该邀请链接已被厨房主人撤销',
  'invite_expired': '该邀请链接已过期，请联系厨房主人重新分享',
  'invite_exhausted': '该邀请链接已达到使用次数上限',
  'chef_invite_requires_app': '共同主厨邀请需要在 App 内使用，不能通过网页直接加入',
  'not_kitchen_manager': '仅店主或共同主厨可执行此操作',
  'cannot_change_owner_role': '不能修改厨房主人的角色',
  'invalid_role': '角色参数无效',
  'rate_limited': '操作过于频繁，请稍后再试',
  'oidc_not_configured': '当前服务端尚未配置该第三方登录方式',
  'wechat_auth_not_configured': '当前服务端尚未配置微信登录',
  'link_code_invalid': '账号绑定码无效或已过期',
  'provider_already_bound': '目标账号已绑定过同类登录方式',
  'email_invalid': '请输入有效的邮箱地址',
  'email_code_required': '请先获取并输入 6 位邮箱验证码',
  'email_code_invalid': '验证码不正确，请核对后重试',
  'email_code_expired': '验证码已过期，请重新获取',
  'email_code_cooldown': '发送过于频繁，请 60 秒后再试',
  'email_code_too_many_attempts': '验证码错误次数过多，请重新获取',
  'email_send_failed': '验证码邮件发送失败，请检查邮箱地址后重试',
  'password_too_short': '密码长度至少为 6 位',
  'email_already_registered': '该邮箱已注册，请直接登录',
  'invalid_credentials': '邮箱或密码不正确',
  'apple_token_invalid': 'Apple 登录验证未通过，请重试',
  'google_token_invalid': 'Google 登录验证未通过，请重试',
  'session_expired': '登录已过期，请重新登录',
  'image_too_large': '图片过大，请选择 10MB 以内的图片',
  'image_upload_failed': '图片上传失败，请重试',
  'forbidden': '没有权限执行该操作',
  'cannot_remove_owner': '不能移除厨房创建人',
  'ai_prompt_required': '请先输入想创建的菜品或菜谱内容',
  'ai_prompt_too_long': '输入内容过长，请精简后再试',
  'ai_quota_exceeded': '今日 AI 生成次数已达上限，明天会自动重置',
  'ai_images_required': '请先选择至少一张美食照片',
  'ai_images_not_found': '所选图片未找到，请重新上传后再试',
  'ai_too_many_images': '单次最多支持识别 9 张照片',
  'ai_batch_not_found': '该草稿批次不存在或已清理',
  'ai_batch_already_confirmed': '这批草稿已经确认加入菜单了',
  'ai_draft_not_found': '找不到这条草稿',
  'ai_drafts_required': '请至少保留一道有效菜品再确认加入菜单',
  'ai_too_many_drafts': '单次最多确认 20 道菜品',
  'invalid_inventory_mode': '库存模式参数无效',
  'invalid_prep_status': '菜品备菜状态无效',
  'invalid_stock_status': '食材余量状态无效',
  'shopping_item_not_found': '找不到这条采购项',
  'friend_code_not_found': '找不到这个好友码，请核对后再试',
  'cannot_friend_self': '不能添加自己为好友哦',
  'user_blocked': '双方已存在屏蔽关系，无法执行此操作',
  'already_friends': '你们已经是好友啦',
  'friend_request_already_sent': '已经发过好友申请了，等对方通过吧',
  'friend_request_not_found': '找不到这条好友记录',
  'wish_dish_required': '请填写想吃的菜名',
  'wish_not_found': '找不到这条许愿记录',
  'invitation_not_found': '找不到这张请客邀请函',
  'invitation_cancelled': '这张请客邀请函已被主人取消',
  'invalid_reaction_kind': '互动类型无效',
  'reason_required': '请选择或填写举报原因',
  'meal_event_title_required': '请先给这次饭局起个名字',
  'meal_event_not_found': '找不到这场饭局，请核对饭局码',
  'meal_event_cancelled': '这场饭局已经取消了',
  'meal_event_locked': '饭局菜单已敲定或已结束，不能再修改投票',
  'meal_event_already_confirmed': '这场饭局的菜单已经确认过了',
  'meal_event_not_confirmed': '请先敲定饭局最终菜单',
  'meal_menu_items_required': '请至少保留一道最终菜品',
  'task_title_required': '请填写分工任务内容',
  'memory_title_required': '请先给这段餐桌回忆起个标题',
  'memory_not_found': '找不到这条美食回忆',
  'memory_already_exists_private': '对方已经为这一顿创建了仅自己可见的私密回忆',
  'note_content_required': '请先写一句留言再发送',
  'invalid_image_path': '图片路径无效或没有权限',
  'entitlement_required': '这款主题属于 Tablejo Plus 进阶主题，解锁后即可永久应用于你的小馆',
  'billing_provider_not_configured': '当前版本尚未开通正式应用内购买，不会产生任何扣费',
  'transaction_already_claimed': '该购买凭证已绑定至其他账号',
  'invalid_product_id': '商品配置无效，请刷新后重试',
};

String friendlyError(Object error) {
  if (error is TimeoutException) return '网络请求超时，请检查连接后重试';
  final raw = error.toString().replaceFirst(RegExp(r'^Exception:\s*'), '').trim();
  final firstLine = raw.split('\n').first.trim();

  if (error is ParallelWaitError ||
      raw.contains('TimeoutException') ||
      firstLine.contains('TimeoutException')) {
    return '网络请求超时，请检查连接后重试';
  }
  if (raw.contains('SocketException') ||
      raw.contains('Failed host lookup') ||
      raw.contains('HandshakeException') ||
      raw.contains('ClientException') ||
      raw.contains('Connection closed') ||
      raw.contains('Connection reset')) {
    return '网络连接不太稳定，请稍后重试';
  }

  final parts = firstLine.split(':');
  final head = parts.first.trim();

  if (head == 'ingredient_shortage' && parts.length >= 4) {
    return '「${parts[1]}」不足：需 ${parts[3]}，当前剩 ${parts[2]}。';
  }
  if (head == 'dish_not_orderable') {
    final name = parts.skip(1).join(':').trim();
    return name.isNotEmpty ? '「$name」暂时不可点' : '这道菜暂时不可点';
  }
  if (head == 'stock_changed' && parts.length >= 3) {
    return '余量已被更新（当前 ${parts[1]}，页面显示 ${parts[2]}），请刷新后重试。';
  }
  if (_rpcErrors.containsKey(head)) {
    return _rpcErrors[head]!;
  }
  for (final entry in _rpcErrors.entries) {
    if (firstLine.contains(entry.key)) {
      return entry.value;
    }
  }
  return firstLine.isEmpty ? '操作失败，请稍后重试' : firstLine;
}
