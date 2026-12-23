# frozen_string_literal: true

# Spike: features that are off (or unused) and that something about this site
# speaks for. Each says why: `reason`, with a `count` or a `name`.
class AdminFeatureSuggestions
  MIN_ACTIVE_MEMBERS = 20 # in 7 days
  MIN_LIKES = 50 # in 30 days
  MIN_NEW_MEMBERS = 10 # in 30 days
  MIN_STAFF = 3
  SUPPORT_CATEGORY = '\m(support|help|questions?|troubleshooting|q&a)\M'

  def self.all = new.all

  def all
    [
      support_category,
      counted(:assign_enabled, :staff, MIN_STAFF) { staff },
      counted(:chat_enabled, :active_members, MIN_ACTIVE_MEMBERS) { active_members },
      (
        counted(:discourse_gamification_enabled, :active_members, MIN_ACTIVE_MEMBERS) do
          active_members
        end
      ),
      counted(:discourse_reactions_enabled, :likes, MIN_LIKES) { likes },
      counted(:enable_badges, :new_members, MIN_NEW_MEMBERS) { new_members },
    ].compact
  end

  private

  def off?(setting) = SiteSetting.has_setting?(setting) && !SiteSetting.get(setting)

  def counted(setting, reason, minimum)
    return if !off?(setting)
    count = yield
    { setting:, reason:, count: } if count >= minimum
  end

  # Solved is on by default, but does nothing until a category uses it.
  def support_category
    return if !SiteSetting.has_setting?(:solved_enabled)
    return if !off?(:solved_enabled) && solved_used?

    name =
      Category
        .where(read_restricted: false)
        .where("name ~* ?", SUPPORT_CATEGORY)
        .order(topic_count: :desc, id: :asc)
        .pick(:name)
    { setting: :solved_enabled, reason: :support_category, name: } if name
  end

  def solved_used?
    SiteSetting.allow_solved_on_all_topics || SiteSetting.enable_solved_tags.present? ||
      DiscourseSolved::CategorySetting.exists?(enable_accepted_answers: true)
  end

  def members = User.real.activated.not_suspended

  def active_members = @active_members ||= members.where(last_seen_at: 7.days.ago..).count

  def new_members = members.where(created_at: 30.days.ago..).count

  def staff = members.where("admin OR moderator").count

  def likes
    UserAction.where(action_type: UserAction::LIKE, created_at: 30.days.ago..).count
  end
end
