# frozen_string_literal: true

module PageObjects
  module Pages
    class AdminBotRoles < PageObjects::Pages::Base
      def visit_bot(bot)
        visit("/admin/users/#{bot.id}/#{bot.username}")
      end

      def grant(role)
        find(".bot-role-actions__grant[data-role='#{role}']").click
        PageObjects::Components::FormKit.new(".grant-bot-role-modal .form-kit").submit
      end

      def verify_totp(code)
        find(".totp-token .second-factor-token-input").fill_in(with: code)
        find(".totp-token button[type='submit']").click
      end

      def has_managed_admin?(text)
        has_css?(".admin-bot-role[data-role='admin'] .value", text:)
      end

      def has_pending_admin?
        has_css?(
          ".admin-bot-role[data-role='admin'] .value",
          text: I18n.t("admin_js.admin.bot_roles.pending"),
        )
      end

      def has_no_pending_admin?
        has_no_css?(
          ".admin-bot-role[data-role='admin'] .value .admin-user__permission-help",
          text: I18n.t("admin_js.admin.bot_roles.pending"),
        )
      end

      def dismiss_email_notice
        find(".dialog-footer .btn-primary").click
      end

      def confirm_email
        click_button(I18n.t("bot_roles.confirm.grant"))
        click_link(I18n.t("bot_roles.confirm.return"))
      end
    end
  end
end
