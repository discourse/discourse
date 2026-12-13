# frozen_string_literal: true

module DiscourseEvents
  module Events
    class PostGeneration < ActiveRecord::Base
      self.table_name = "discourse_event_post_generations"
    end
  end
end

# == Schema Information
#
# Table name: discourse_event_post_generations
#
#  generation :bigint           not null
#  post_id    :integer          not null, primary key
#
# Foreign Keys
#
#  fk_rails_...  (post_id => posts.id) ON DELETE => cascade
#
