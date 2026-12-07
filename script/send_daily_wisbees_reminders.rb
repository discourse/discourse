# frozen_string_literal: true

require "json"
require "date"

DASHBOARD_JSON = "/src/public/ipo_dashboard_data.json"
REMINDERS_KEY = "wisbees_reminders"
LAST_EMAIL_DATE_KEY = "wisbees_last_reminder_email_date"

dashboard_lookup = {}
if File.exist?(DASHBOARD_JSON)
  begin
    data = JSON.parse(File.read(DASHBOARD_JSON))
    %w[open_ipos upcoming_ipos closed_ipos].each do |bucket|
      Array(data[bucket]).each do |ipo|
        next unless ipo.is_a?(Hash)
        slug = ipo["slug"].to_s.downcase
        name = ipo["name"].to_s.downcase
        dashboard_lookup["ipo:#{slug}"] = ipo if slug.present?
        dashboard_lookup["ipo:#{name}"] = ipo if name.present?
      end
    end
    Array(data["nfos"]).each do |nfo|
      next unless nfo.is_a?(Hash)
      sid = nfo["scheme_id"].to_s.downcase
      slug = nfo["slug"].to_s.downcase
      name = nfo["name"].to_s.downcase
      dashboard_lookup["nfo:#{sid}"] = nfo if sid.present?
      dashboard_lookup["nfo:#{slug}"] = nfo if slug.present?
      dashboard_lookup["nfo:#{name}"] = nfo if name.present?
    end
  rescue => e
    puts "[DailyReminders] Warning reading #{DASHBOARD_JSON}: #{e.message}"
  end
end

today_iso = Date.today.iso8601
sent_count = 0
skipped_today = 0

UserCustomField.where(name: REMINDERS_KEY).find_each do |ucf|
  next if ucf.value.blank?
  user = User.find_by(id: ucf.user_id)
  next unless user&.active? && user.email.present?

  begin
    reminders = JSON.parse(ucf.value)
  rescue JSON::ParserError
    next
  end
  next unless reminders.is_a?(Array) && reminders.any?

  last_sent = user.custom_fields[LAST_EMAIL_DATE_KEY].to_s.strip
  if last_sent == today_iso
    skipped_today += 1
    next
  end

  enriched = reminders.map do |r|
    kind = (r["kind"].to_s.upcase == "NFO") ? "nfo" : "ipo"
    slug = r["slug"].to_s.downcase
    name = r["name"].to_s.downcase
    live = dashboard_lookup["#{kind}:#{slug}"] || dashboard_lookup["#{kind}:#{name}"]
    if live
      if kind == "nfo"
        r.merge(
          "status_label" => live["status"].presence || r["status_label"],
          "open_date" => live["launch_date"].presence || r["open_date"],
          "close_date" => live["closure_date"].presence || r["close_date"],
          "price_band" => live["nav_price"].presence || r["price_band"],
          "category" => live["amc"].presence || r["category"],
        )
      else
        r.merge(
          "status_label" => live["status"].presence || r["status_label"],
          "open_date" => live["open"].presence || r["open_date"],
          "close_date" => live["close"].presence || r["close_date"],
          "price_band" => live["price"].presence || live["offer_price"].presence || r["price_band"],
          "category" => live["category"].presence || r["category"],
        )
      end
    else
      r
    end
  end

  begin
    WisbeesReminderMailer.daily_digest(user, enriched).deliver_now
    user.custom_fields[LAST_EMAIL_DATE_KEY] = today_iso
    user.save_custom_fields(true)
    sent_count += 1
    puts "[DailyReminders] Sent daily digest (#{enriched.length} items) -> #{user.username} <#{user.email}>"
  rescue => e
    puts "[DailyReminders] Failed for #{user.email}: #{e.class} #{e.message}"
  end
end

puts "[DailyReminders] Completed for #{today_iso}: sent=#{sent_count}, already_sent_today=#{skipped_today}"
