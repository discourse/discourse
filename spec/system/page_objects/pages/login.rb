# frozen_string_literal: true

module PageObjects
  module Pages
    class Login < PageObjects::Pages::Base
      def open?
        has_css?(".login-fullpage")
      end

      def closed?
        has_no_css?(".login-fullpage")
      end

      def open
        visit("/login")
        self
      end

      def open_with_redirect(redirect_path)
        visit("/login?redirect=#{redirect_path}")
        self
      end

      def open_from_header
        find(".login-button").click
      end

      def click(selector)
        if page.has_css?("html.mobile-view", wait: 0)
          expect(page).to have_no_css(".d-modal.is-animating")
        end
        find(selector).click
      end

      def open_signup
        click("#new-account-link")
      end

      def click_login
        click("#login-button")
      end

      def start_password_login
        page.driver.with_browser_page { |browser_page| browser_page.locator("#login-button").click }
      end

      def open_code_login
        click("#one-time-code-link")
      end

      def start_code_request(email)
        open_code_login
        find(".code-login-form__email-step input[type='email']").fill_in(with: email)
        page.driver.with_browser_page do |browser_page|
          browser_page.locator(".code-login-form__continue").click
        end
      end

      def start_account_creation(username)
        fill_in("code-login-username", with: username)
        page.driver.with_browser_page do |browser_page|
          browser_page.locator(".code-login-form__continue-to-site:not([disabled])").click
        end
      end

      def start_approval_request(username)
        fill_in("code-login-username", with: username)
        page.driver.with_browser_page do |browser_page|
          browser_page.locator(".code-login-form__submit-approval:not([disabled])").click
        end
      end

      def start_code_verification(code)
        page.driver.with_browser_page do |browser_page|
          browser_page.locator(".d-otp-input").fill(code)
        end
      end

      def has_logged_in_user?
        has_css?(".header-dropdown-toggle.current-user")
      end

      def has_code_request_pending?(email)
        has_field?("email", with: email, readonly: true) &&
          has_css?(".code-login-form__continue[disabled]")
      end

      def has_login_pending?
        has_button?(I18n.t("js.login.logging_in"), disabled: true) &&
          has_css?("#one-time-code-link[aria-disabled='true']")
      end

      def has_code_verification_pending?
        has_css?(".code-login-form__verify[disabled]") &&
          has_css?(".code-login-form__change-email[disabled]")
      end

      def has_code_input_disabled?
        has_css?(".d-otp-input[disabled]")
      end

      def try_code_login_while_verifying(email)
        page.driver.with_browser_page do |browser_page|
          browser_page.locator("#login-account-name").fill(email)
          browser_page.locator("#one-time-code-link").press("Enter")
        end
      end

      def has_resend_disabled?
        has_css?(".code-login-form__resend[disabled]")
      end

      def email_login_link
        click("#email-login-link")
      end

      def forgot_password
        click("#forgot-password-link")
      end

      def fill_input(selector, text)
        if page.has_css?("html.mobile-view", wait: 0)
          expect(page).to have_no_css(".d-modal.is-animating")
        end
        find(selector).fill_in(with: text)
      end

      def fill_username(username)
        fill_input("#login-account-name", username)
        self
      end

      def fill_password(password)
        fill_input("#login-account-password", password)
        self
      end

      def fill(username: nil, password: nil)
        fill_username(username) if username
        fill_password(password) if password
        self
      end

      def click_social_button(provider)
        click(".btn-social.#{provider}")
      end
    end
  end
end
