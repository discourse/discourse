# frozen_string_literal: true

class WebCrawlerRequest < ActiveRecord::Base
  include CachedCounting

  # the unique index on (date, user_agent) can't hold rows larger than ~2700 bytes
  MAX_USER_AGENT_BYTES = 1000

  cattr_accessor :max_record_age, :max_records_per_day

  # only keep the top records based on request count
  self.max_records_per_day = 200

  # delete records older than this
  self.max_record_age = 30.days

  def self.truncate_user_agent(user_agent)
    return "" if user_agent.nil?

    user_agent = HttpUserAgentEncoder.ensure_utf8(user_agent.to_s)
    user_agent = user_agent.delete("\0") if user_agent.include?("\0")

    if user_agent.bytesize > MAX_USER_AGENT_BYTES
      user_agent = user_agent.byteslice(0, MAX_USER_AGENT_BYTES).scrub("")
    end

    user_agent
  end

  def self.increment!(user_agent)
    perform_increment!(truncate_user_agent(user_agent))
  end

  def self.write_cache!(user_agent, count, date)
    # counters queued before truncation was introduced may still be oversized
    user_agent = truncate_user_agent(user_agent)

    DB.exec(<<~SQL, date: date, user_agent: user_agent, count: count)
      INSERT INTO web_crawler_requests (date, user_agent, count)
      VALUES (:date, :user_agent, :count)
      ON CONFLICT (date, user_agent)
      DO UPDATE SET count = web_crawler_requests.count + excluded.count
    SQL
  end
end

# == Schema Information
#
# Table name: web_crawler_requests
#
#  id         :bigint           not null, primary key
#  count      :integer          default(0), not null
#  date       :date             not null
#  user_agent :string           not null
#
# Indexes
#
#  index_web_crawler_requests_on_date_and_user_agent  (date,user_agent) UNIQUE
#
