# frozen_string_literal: true

class WisbeesReminderMailer < ActionMailer::Base
  include Email::BuildEmailHelper

  def reminder_confirmation(user, reminder)
    @user = user
    @reminder = reminder || {}
    name = @reminder["name"].to_s.strip
    kind = (@reminder["kind"].to_s.upcase == "NFO") ? "NFO" : "IPO"
    category = @reminder["category"].to_s.strip
    open_date = @reminder["open_date"].to_s.strip
    close_date = @reminder["close_date"].to_s.strip
    price_band = @reminder["price_band"].to_s.strip
    status_label = @reminder["status_label"].to_s.strip
    dashboard_url = "#{Discourse.base_url}/c/ipo-nfo/5"

    subject = "[WisBees] Reminder set: #{name} (#{kind})"

    text_lines = [
      "Hi #{user.username},",
      "",
      "You have set a daily alert on WisBees for #{name} (#{kind}).",
      (category.present? ? "Category: #{category}" : nil),
      (status_label.present? ? "Status: #{status_label}" : nil),
      (price_band.present? ? "Price / NAV: #{price_band}" : nil),
      (open_date.present? ? "Open Date: #{open_date}" : nil),
      (close_date.present? ? "Close Date: #{close_date}" : nil),
      "",
      "You will receive one daily morning digest email for your tracked IPOs & NFOs.",
      "",
      "View live details & documents on WisBees:",
      dashboard_url,
      "",
      "— Wisbees IPO & NFO Desk",
    ].compact

    esc = ->(s) { ERB::Util.html_escape(s.to_s) }

    detail_rows = []
    detail_rows << ["Issue", name]
    detail_rows << ["Segment", kind + (category.present? ? " · #{category}" : "")]
    detail_rows << ["Status", status_label] if status_label.present?
    detail_rows << ["Price / Offer", price_band] if price_band.present?
    detail_rows << ["Open Date", open_date] if open_date.present?
    detail_rows << ["Close Date", close_date] if close_date.present?

    rows_html =
      detail_rows
        .map do |label, val|
          "<tr><td style=\"padding:8px 12px;border-bottom:1px solid #e5e7eb;color:#64748b;font-size:13px;width:130px;\">#{esc.call(label)}</td><td style=\"padding:8px 12px;border-bottom:1px solid #e5e7eb;color:#0f172a;font-size:13px;font-weight:600;\">#{esc.call(val)}</td></tr>"
        end
        .join

    html_body = <<~HTML
      <div style="font-family:-apple-system,BlinkMacSystemFont,'Segoe UI',Roboto,sans-serif;max-width:560px;margin:0 auto;color:#0f172a;">
        <div style="background:#059669;color:#ffffff;padding:18px 22px;border-radius:10px 10px 0 0;">
          <div style="font-size:12px;letter-spacing:0.06em;text-transform:uppercase;opacity:0.9;">Wisbees Alert Confirmation</div>
          <h2 style="margin:6px 0 0;font-size:20px;line-height:1.3;">#{esc.call(name)}</h2>
        </div>
        <div style="border:1px solid #e5e7eb;border-top:none;border-radius:0 0 10px 10px;padding:20px 22px;background:#ffffff;">
          <p style="margin:0 0 14px;font-size:14px;line-height:1.5;color:#334155;">
            Hi <strong>#{esc.call(user.username)}</strong>, your reminder is active. We will send you <strong>one daily morning update</strong> with open/close schedules and status changes.
          </p>
          <table style="width:100%;border-collapse:collapse;border:1px solid #e5e7eb;border-radius:8px;margin-bottom:18px;">
            #{rows_html}
          </table>
          <div style="text-align:left;">
            <a href="#{esc.call(dashboard_url)}" style="display:inline-block;background:#0f172a;color:#ffffff;text-decoration:none;padding:10px 18px;border-radius:8px;font-size:13px;font-weight:600;">
              Open on Wisbees →
            </a>
          </div>
          <p style="margin:18px 0 0;font-size:12px;color:#64748b;">
            Sent to #{esc.call(user.email)} because you clicked Remind me on Wisbees (max 1 email per day).
          </p>
        </div>
      </div>
    HTML

    build_email(
      user.email,
      subject: subject,
      body: text_lines.join("\n"),
      html_override: html_body,
    )
  end

  def daily_digest(user, reminders)
    @user = user
    @reminders = Array(reminders)
    dashboard_url = "#{Discourse.base_url}/c/ipo-nfo/5"
    today_label = Time.now.strftime("%d %b %Y")
    count = @reminders.length

    subject = "[Wisbees] Daily IPO & NFO Reminder (#{count} tracked) — #{today_label}"

    text_lines = [
      "Hi #{user.username},",
      "",
      "Here is your daily Wisbees reminder summary for #{today_label}:",
      "",
    ]
    @reminders.each_with_index do |r, idx|
      kind = (r["kind"].to_s.upcase == "NFO") ? "NFO" : "IPO"
      parts = ["#{idx + 1}. #{r['name']} (#{kind})"]
      parts << "Status: #{r['status_label']}" if r["status_label"].present?
      parts << "Price/NAV: #{r['price_band']}" if r["price_band"].present?
      parts << "Open: #{r['open_date']}" if r["open_date"].present?
      parts << "Close: #{r['close_date']}" if r["close_date"].present?
      text_lines << parts.join(" | ")
    end
    text_lines += [
      "",
      "View all live IPOs, NFOs & documents on Wisbees:",
      dashboard_url,
      "",
      "— Wisbees IPO & NFO Desk",
    ]

    esc = ->(s) { ERB::Util.html_escape(s.to_s) }
    rows_html =
      @reminders
        .map do |r|
          kind = (r["kind"].to_s.upcase == "NFO") ? "NFO" : "IPO"
          schedule = [r["open_date"], r["close_date"]].reject(&:blank?).join(" – ")
          schedule = "TBA" if schedule.blank?
          status = r["status_label"].presence || "Tracked"
          price = r["price_band"].presence || "TBA"
          <<~ROW
            <tr>
              <td style="padding:10px 12px;border-bottom:1px solid #e5e7eb;font-size:13px;font-weight:600;color:#0f172a;">
                #{esc.call(r["name"])}
                <div style="font-size:11px;font-weight:500;color:#64748b;margin-top:2px;">#{esc.call(kind)}#{r["category"].present? ? " · #{esc.call(r["category"])}" : ""}</div>
              </td>
              <td style="padding:10px 12px;border-bottom:1px solid #e5e7eb;font-size:12.5px;color:#334155;">#{esc.call(status)}</td>
              <td style="padding:10px 12px;border-bottom:1px solid #e5e7eb;font-size:12.5px;color:#334155;">#{esc.call(price)}</td>
              <td style="padding:10px 12px;border-bottom:1px solid #e5e7eb;font-size:12.5px;color:#334155;">#{esc.call(schedule)}</td>
            </tr>
          ROW
        end
        .join

    html_body = <<~HTML
      <div style="font-family:-apple-system,BlinkMacSystemFont,'Segoe UI',Roboto,sans-serif;max-width:620px;margin:0 auto;color:#0f172a;">
        <div style="background:#059669;color:#ffffff;padding:18px 22px;border-radius:10px 10px 0 0;">
          <div style="font-size:12px;letter-spacing:0.06em;text-transform:uppercase;opacity:0.9;">Wisbees Daily Morning Reminder · #{esc.call(today_label)}</div>
          <h2 style="margin:6px 0 0;font-size:20px;line-height:1.3;">Your #{count} Tracked #{count == 1 ? "Issue" : "Issues"}</h2>
        </div>
        <div style="border:1px solid #e5e7eb;border-top:none;border-radius:0 0 10px 10px;padding:20px 22px;background:#ffffff;">
          <p style="margin:0 0 14px;font-size:14px;line-height:1.5;color:#334155;">
            Good morning <strong>#{esc.call(user.username)}</strong>, here is your daily once-a-day update for the IPOs &amp; NFOs you are tracking on Wisbees:
          </p>
          <table style="width:100%;border-collapse:collapse;border:1px solid #e5e7eb;border-radius:8px;margin-bottom:18px;">
            <thead>
              <tr style="background:#f8fafc;">
                <th style="text-align:left;padding:8px 12px;border-bottom:1px solid #e5e7eb;font-size:11.5px;color:#64748b;text-transform:uppercase;">Issue</th>
                <th style="text-align:left;padding:8px 12px;border-bottom:1px solid #e5e7eb;font-size:11.5px;color:#64748b;text-transform:uppercase;">Status</th>
                <th style="text-align:left;padding:8px 12px;border-bottom:1px solid #e5e7eb;font-size:11.5px;color:#64748b;text-transform:uppercase;">Price / NAV</th>
                <th style="text-align:left;padding:8px 12px;border-bottom:1px solid #e5e7eb;font-size:11.5px;color:#64748b;text-transform:uppercase;">Schedule</th>
              </tr>
            </thead>
            <tbody>
              #{rows_html}
            </tbody>
          </table>
          <div style="text-align:left;">
            <a href="#{esc.call(dashboard_url)}" style="display:inline-block;background:#0f172a;color:#ffffff;text-decoration:none;padding:10px 18px;border-radius:8px;font-size:13px;font-weight:600;">
              View Live Dashboard on Wisbees →
            </a>
          </div>
          <p style="margin:18px 0 0;font-size:12px;color:#64748b;">
            Sent once daily to #{esc.call(user.email)} for your active Wisbees reminders.
          </p>
        </div>
      </div>
    HTML

    build_email(
      user.email,
      subject: subject,
      body: text_lines.join("\n"),
      html_override: html_body,
    )
  end
end
