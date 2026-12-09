# frozen_string_literal: true

module PageObjects
  module Pages
    class SecondFactorAuth < Base
      def verify_totp(code)
        find(".totp-token .second-factor-token-input").fill_in(with: code)
        find(".totp-token button[type='submit']").click
      end
    end
  end
end
