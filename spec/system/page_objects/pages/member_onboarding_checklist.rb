# frozen_string_literal: true

module PageObjects
  module Pages
    class MemberOnboardingChecklist < Base
      def open
        visit("/latest")
        self
      end

      def toggle(title)
        within(".member-onboarding-checklist") { click_button(title, exact: true) }
      end

      def toggle_with_keyboard(title)
        within(".member-onboarding-checklist") { find_button(title, exact: true).send_keys(:space) }
      end

      def follow_link_with_keyboard(text)
        within(".member-onboarding-checklist") { find_link(text, exact: true).send_keys(:enter) }
      end

      def follow_guidelines
        within(".member-onboarding-checklist") { click_link("Read guidelines", exact: true) }
      end

      def has_icon_controls?
        has_css?("button[title='Minimize'][aria-expanded='true'] .d-icon-angle-up") &&
          has_css?("button[title='Dismiss checklist'] .d-icon-xmark")
      end

      def minimize
        click_button("Minimize", exact: true)
      end

      def expand
        click_button("Expand", exact: true)
      end

      def dismiss
        click_button("Dismiss checklist", exact: true)
      end

      def has_progress?(text)
        has_css?(".member-onboarding-checklist__progress", text: text)
      end

      def has_completed_item?(title)
        has_css?(".member-onboarding-checklist .onboarding-step", text: title) do |item|
          item.has_css?("button[aria-pressed='true']")
        end
      end

      def has_minimized_checklist?
        has_button?("Expand", exact: true) &&
          has_no_css?(".member-onboarding-checklist .onboarding-step")
      end

      def complete_with_paused_countdown(title)
        click_button(title, exact: true)
        find(".member-onboarding-checklist__celebration")
        advance_countdown_animation(0)
      end

      def pause_dismissal_fade
        page.execute_script(<<~JS)
          const checklist = document.querySelector('.member-onboarding-checklist');
          new MutationObserver(() => {
            checklist.getAnimations().forEach((animation) => {
              animation.pause();
              animation.currentTime = animation.effect.getTiming().duration / 2;
            });
          }).observe(checklist, { attributes: true, attributeFilter: ['class'] });
        JS
      end

      def finish_countdown
        find(".member-onboarding-checklist__countdown-bar").execute_script(
          "this.getAnimations()[0].finish()",
        )
      end

      def finish_dismissal_fade
        find(".member-onboarding-checklist").execute_script(
          "this.getAnimations().forEach((animation) => animation.finish())",
        )
      end

      def advance_countdown_animation(milliseconds)
        find(".member-onboarding-checklist__countdown-bar").execute_script(<<~JS, milliseconds)
          const animation = this.getAnimations()[0];
          animation.pause();
          animation.currentTime = arguments[0];
        JS
      end

      def has_stepped_countdown?
        has_css?(".member-onboarding-checklist__countdown-bar") do |bar|
          bar.evaluate_script("this.getAnimations()[0].effect.getTiming().easing === 'steps(3)'")
        end
      end

      def has_fading_checklist?
        has_css?(".member-onboarding-checklist.--dismissing")
      end

      def close_completion
        click_button("Dismiss", exact: true)
      end

      def has_completion_summary?
        has_celebration? && has_no_css?(".member-onboarding-checklist .onboarding-step") &&
          has_button?("Dismiss", exact: true) &&
          has_css?(".member-onboarding-checklist__close:focus")
      end

      def has_confetti?
        has_css?(".member-onboarding-checklist__confetti")
      end

      def has_no_confetti?
        has_no_css?(".member-onboarding-checklist__confetti")
      end

      def has_celebration?
        has_css?(
          ".member-onboarding-checklist__celebration",
          text: I18n.t("js.member_onboarding.complete"),
        )
      end

      def has_no_checklist?
        has_no_css?(".member-onboarding-checklist")
      end

      def has_profile_link?
        has_css?(
          ".member-onboarding-checklist a[href='/my/preferences/profile']",
          text: "Complete profile",
        )
      end
    end
  end
end
