const fail=(message,status=400)=>Object.assign(new Error(message),{status});
// Caller owns one transaction including this deletion and the administrator audit.
export function deleteAccount(db, input) {
  const user=db.prepare('SELECT u.id,u.email,p.phone,p.real_name FROM users u LEFT JOIN account_profiles p ON p.user_id=u.id WHERE u.id=?').get(input.id ?? '');
  if(!user)throw fail('账号不存在',404);
  const confirmation=user.phone || user.email;
  if(input.confirmation!==confirmation)throw fail('请输入该账号的完整手机号或登录邮箱确认删除');
  // Consumed activation codes must never become redeemable after deletion.
  db.prepare('UPDATE activation_codes SET redeemed_by=NULL,revoked=1 WHERE redeemed_by=?').run(user.id);
  db.prepare('UPDATE membership_events SET user_id=NULL WHERE user_id=?').run(user.id);
  // Review-owned images/moderation/likes/replies cascade with their review.
  db.prepare('DELETE FROM shared_staff_reviews WHERE user_id=?').run(user.id);
  // Preserve other users\' replies when removing the deleted author\'s comments.
  db.prepare('UPDATE review_comments SET parent_id=NULL WHERE parent_id IN (SELECT id FROM review_comments WHERE user_id=?)').run(user.id);
  for(const table of ['review_comments','review_likes','review_staff_requests',
    'mobile_push_devices','sessions','data_requests','legacy_migrations',
    'data_cleanup_events','snapshot_history','snapshots','membership_reminders',
    'membership_trials','memberships','user_activity','account_profiles']) {
    db.prepare(`DELETE FROM ${table} WHERE user_id=?`).run(user.id);
  }
  db.prepare('DELETE FROM users WHERE id=?').run(user.id);
  return {id:user.id,phone:user.phone ?? '',name:user.real_name ?? ''};
}
