# frozen_string_literal: true

class WisbeesRemindersController < ApplicationController
  requires_login

  skip_before_action :check_xhr, :preload_json, :redirect_to_login_if_required

  CUSTOM_FIELD_KEY = "wisbees_reminders"
  LAST_EMAIL_DATE_KEY = "wisbees_last_reminder_email_date"

  def index
    render json: {
      reminders: stored_reminders,
      user: {
        id: current_user.id,
        username: current_user.username,
        email: current_user.email,
      },
    }
  end

  def create
    payload = reminder_params
    slug = payload[:slug].to_s.strip
    name = payload[:name].to_s.strip
    if slug.blank? && name.blank?
      return render json: { error: "Missing reminder identifier" }, status: :unprocessable_entity
    end

    item = {
      "slug" => slug.presence || name.downcase.gsub(/[^a-z0-9]+/, "-").gsub(/^-|-$/, ""),
      "name" => name.presence || slug,
      "kind" => (payload[:kind].to_s.upcase == "NFO") ? "NFO" : "IPO",
      "category" => payload[:category].to_s,
      "open_date" => payload[:open_date].to_s,
      "close_date" => payload[:close_date].to_s,
      "price_band" => payload[:price_band].to_s,
      "status_label" => payload[:status_label].to_s,
      "added_at" => Time.now.utc.iso8601,
    }

    list = stored_reminders.reject { |r| matching_item?(r, item["slug"], item["name"]) }
    list << item

    today_iso = Date.today.iso8601
    last_sent = current_user.custom_fields[LAST_EMAIL_DATE_KEY].to_s.strip
    already_emailed_today = (last_sent == today_iso)

    email_sent = false
    email_error = nil

    if !already_emailed_today && current_user.email.present?
      begin
        WisbeesReminderMailer.reminder_confirmation(current_user, item).deliver_now
        email_sent = true
        current_user.custom_fields[LAST_EMAIL_DATE_KEY] = today_iso
      rescue => e
        email_error = e.message
        Rails.logger.warn("[WisbeesReminders] Email delivery failed for #{current_user.email}: #{e.class} #{e.message}")
      end
    end

    save_reminders(list)

    render json: {
      status: "added",
      reminder: item,
      reminders: list,
      email_sent: email_sent,
      already_emailed_today: already_emailed_today,
      email: current_user.email,
      email_error: email_error,
    }
  end

  def destroy
    slug = params[:slug].to_s.strip
    name = params[:name].to_s.strip
    if slug.blank? && name.blank?
      return render json: { error: "Missing reminder identifier" }, status: :unprocessable_entity
    end

    list = stored_reminders.reject { |r| matching_item?(r, slug, name) }
    save_reminders(list)

    render json: {
      status: "removed",
      reminders: list,
    }
  end

  private

  def reminder_params
    src = params[:reminder].is_a?(ActionController::Parameters) ? params[:reminder] : params
    src.permit(:slug, :name, :kind, :category, :open_date, :close_date, :price_band, :status_label)
  end

  def stored_reminders
    raw = current_user.custom_fields[CUSTOM_FIELD_KEY]
    return [] if raw.blank?
    parsed = JSON.parse(raw)
    parsed.is_a?(Array) ? parsed : []
  rescue JSON::ParserError
    []
  end

  def save_reminders(list)
    current_user.custom_fields[CUSTOM_FIELD_KEY] = list.to_json
    current_user.save_custom_fields(true)
  end

  def matching_item?(r, slug, name)
    r_slug = r["slug"].to_s
    r_name = r["name"].to_s
    (slug.present? && (r_slug == slug || r_name == slug)) ||
      (name.present? && (r_slug == name || r_name == name))
  end
end
