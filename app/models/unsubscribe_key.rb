# frozen_string_literal: true

class UnsubscribeKey < ActiveRecord::Base
  belongs_to :user
  belongs_to :post
  belongs_to :topic

  before_create :generate_random_key

  ALL_TYPE = "all"
  DIGEST_TYPE = "digest"
  TOPIC_TYPE = "topic"

  class << self
    def create_key_for(user, type, post: nil)
      unsubscribe_key = new(user_id: user.id, unsubscribe_key_type: type)

      if type == TOPIC_TYPE
        unsubscribe_key.topic_id = post.topic_id
        unsubscribe_key.post_id = post.id
      end

      unsubscribe_key.save!
      unsubscribe_key.key
    end

    def create_url_for(user, type, post: nil)
      "#{Discourse.base_url}/email/unsubscribe/#{create_key_for(user, type, post:)}"
    end

    def get_unsubscribe_strategy_for(key)
      strategies = {
        DIGEST_TYPE => EmailControllerHelper::DigestEmailUnsubscriber,
        TOPIC_TYPE => EmailControllerHelper::TopicEmailUnsubscriber,
        ALL_TYPE => EmailControllerHelper::BaseEmailUnsubscriber,
      }.merge(*DiscoursePluginRegistry.email_unsubscribers)

      strategies.fetch(
        key.unsubscribe_key_type,
        EmailControllerHelper::UnknownEmailUnsubscriber,
      ).new(key)
    end
  end

  def associated_topic
    @associated_topic ||= topic || post&.topic
  end

  private

  def generate_random_key
    self.key = SecureRandom.hex(32)
  end
end

# == Schema Information
#
# Table name: unsubscribe_keys
#
#  key                  :string(64)       not null, primary key
#  unsubscribe_key_type :string
#  created_at           :datetime         not null
#  updated_at           :datetime         not null
#  post_id              :integer
#  topic_id             :integer
#  user_id              :integer          not null
#
# Indexes
#
#  index_unsubscribe_keys_on_created_at  (created_at)
#
