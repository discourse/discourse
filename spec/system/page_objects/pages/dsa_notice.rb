# frozen_string_literal: true

module PageObjects
  module Pages
    class DsaNotice < Base
      def visit_form
        visit("/dsa/report-illegal-content")
        self
      end

      def form
        PageObjects::Components::FormKit.new(".dsa-notice .form-kit")
      end

      def has_notice_form?
        has_css?(".dsa-notice .form-kit")
      end

      def request_email_code
        click_button(I18n.t("js.dsa_notice.get_email_code"))
      end

      def fill_verification_code(code)
        page.driver.with_browser_page do |browser_page|
          browser_page.locator(".dsa-notice .d-otp-input").fill(code)
        end
      end

      def has_verified_email?
        has_button?(I18n.t("js.dsa_notice.email_verified"), disabled: true)
      end

      def has_confirmation?
        has_css?(".dsa-notice h1", text: I18n.t("js.dsa_notice.received"))
      end

      def submit_report(content_url:, name:, explanation:)
        form.field("content_url").fill_in(content_url)
        form.field("name").fill_in(name)
        form.field("explanation").fill_in(explanation)
        form.field("declaration").check
        form.submit
      end
    end
  end
end
