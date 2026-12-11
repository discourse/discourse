# frozen_string_literal: true

class CategoryDestroyer
  def self.deletion_blocker(category, include_topic_count: false)
    return { reason: :uncategorized } if category.uncategorized?
    return { reason: :has_subcategories } if category.subcategories.exists?

    topics = Topic.where(category_id: category.id).where.not(id: category.topic_id)
    if include_topic_count
      count = [topics.count, category.topic_count].max
      return { reason: :has_topics, count: } if count.positive?
    elsif topics.exists?
      return { reason: :has_topics }
    end

    nil
  end

  def self.destroy_empty(guardian, category)
    destroy(guardian, category) do |target|
      yield target if block_given?
      raise Discourse::InvalidAccess if deletion_blocker(target)
    end
  end

  def self.destroy(guardian, category)
    Category.transaction do
      category.lock!
      guardian.ensure_can_delete!(category)
      yield category if block_given?
      StaffActionLogger.new(guardian.user).log_category_deletion(category)
      category.destroy!
    end

    Discourse.cache.delete(Categories::TypeRegistry::COUNTS_CACHE_KEY)
    category
  end
end
