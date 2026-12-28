# frozen_string_literal: true

class GroupMentionsUpdater
  def self.update(current_name, previous_name)
    Post
      .where(
        "cooked LIKE '%class=\"mention-group%' AND raw LIKE :previous_name",
        previous_name: "%@#{previous_name}%",
      )
      .find_in_batches do |posts|
        posts.each do |post|
          post
            .raw
            .gsub!(/(^|\s)(@#{previous_name})(\s|$)/) do
              "#{Regexp.last_match(1)}@#{current_name}#{Regexp.last_match(3)}"
            end
          post.save!(validate: false)
          post.sync_first_post_caches
        end
      end
  end
end
