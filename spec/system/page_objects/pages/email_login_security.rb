# frozen_string_literal: true

module PageObjects
  module Pages
    class EmailLoginSecurity < Base
      def open_email_link(token)
        visit("/session/email-login/#{token}")
        self
      end

      def confirm_email_login
        find(".email-login-form .btn-primary").click
        self
      end

      def confirm_code_login
        find(".code-login-form__confirm-password-removal").click
        self
      end

      def request_login_code(email)
        visit("/login")
        find("#one-time-code-link").click()
        find(".code-login-form__email-step input[type='email']").fill_in(with: email)
        find(".code-login-form__continue").click
        expect(page).to have_css(".code-login-form__code-step")
        self
      end

      def enter_login_code(code)
        find(".d-otp-input").fill_in(with: code)
        self
      end
    end
  end
end
