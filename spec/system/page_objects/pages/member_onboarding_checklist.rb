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

      def has_compact_rows?(stacked:)
        has_css?(".member-onboarding-checklist__item", count: 3) do |row|
          row.evaluate_script(<<~JS)
            (() => {
              const title = this.querySelector('strong').getBoundingClientRect();
              const description = this.querySelector('p').getBoundingClientRect();
              const action = this.querySelector('a').getBoundingClientRect();
              const check = this.querySelector('button').getBoundingClientRect();
              const descriptionPosition = #{stacked} ? description.top >= title.bottom : description.left >= title.right && description.top < title.bottom;
              return descriptionPosition && action.left >= title.right && check.right <= title.left && action.right <= window.innerWidth;
            })()
          JS
        end
      end

      def within_reading_area?
        has_css?(".member-onboarding-checklist") { |widget| widget.evaluate_script(<<~JS) }
            (() => {
              const checklist = this.getBoundingClientRect();
              const content = document.querySelector('#main-container').getBoundingClientRect();
              return Math.abs(checklist.left - content.left) <= 1 && Math.abs(checklist.right - content.right) <= 1;
            })()
          JS
      end

      def has_compact_progress_bar?
        has_css?(".member-onboarding-checklist progress") do |progress|
          progress.evaluate_script(<<~JS)
            (() => {
              const bar = this.getBoundingClientRect();
              const checklist = this.closest('.member-onboarding-checklist').getBoundingClientRect();
              return bar.width > 0 && bar.width < checklist.width / 2;
            })()
          JS
        end
      end

      def follow_link_with_keyboard(text)
        within(".member-onboarding-checklist") { find_link(text, exact: true).send_keys(:enter) }
      end

      def follow_guidelines
        within(".member-onboarding-checklist") { click_link("Read guidelines", exact: true) }
      end

      def has_consistent_action_colors?
        has_css?(".member-onboarding-checklist__action", count: 3) do |link|
          # Browsers conceal visited colors; the button token also controls :visited.
          link.evaluate_script(<<~JS)
            (() => {
              const style = getComputedStyle(this);
              const probe = document.createElement('span');
              probe.style.color = style.getPropertyValue('--d-button-transparent-text-color');
              probe.style.display = 'none';
              document.body.appendChild(probe);
              const visitedColor = getComputedStyle(probe).color;
              probe.remove();
              const actual = style.color.match(/[0-9.]+/g).map(Number);
              const expected = visitedColor.match(/[0-9.]+/g).map(Number);
              // Percentage palette values can round differently by one RGB unit.
              return actual.length === expected.length && actual.every((channel, index) => Math.abs(channel - expected[index]) <= 1);
            })()
          JS
        end
      end

      def has_icon_controls?
        has_css?("button[title='Minimize'][aria-expanded='true'] .d-icon-chevron-up") &&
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
        has_css?(".member-onboarding-checklist__item.--complete", text: title) do |item|
          item.has_css?("button[aria-pressed='true']")
        end
      end

      def above_welcome_banner?
        has_css?(".welcome-banner") do |banner|
          banner.evaluate_script(
            "this.getBoundingClientRect().top >= document.querySelector('.member-onboarding-checklist').getBoundingClientRect().bottom",
          )
        end
      end

      def has_minimized_checklist?
        has_button?("Expand", exact: true) && has_no_css?(".member-onboarding-checklist__items")
      end

      def complete_with_paused_clock(title, preview: false)
        prepare_completion_visuals
        pause_completion_clock
        click_button(title, exact: true)
        advance_completion_clock(100)
        find(".member-onboarding-checklist__celebration")
        advance_completion_clock(100)
        advance_countdown_animation(0)
      end

      def pause_completion_clock
        page.execute_script(<<~JS)
          (() => {
            const realNow = Date.now;
            const realSetTimeout = window.setTimeout;
            const realClearTimeout = window.clearTimeout;
            const start = realNow.call(Date);
            const held = new Map();
            let elapsed = 0;
            let nextId = 0;

            Date.now = () => start + elapsed;
            window.setTimeout = (callback, delay, ...args) => {
              if (!(delay > 0)) {
                return realSetTimeout(callback, delay, ...args);
              }
              const id = --nextId;
              held.set(id, { callback, args, due: elapsed + delay });
              return id;
            };
            window.clearTimeout = (id) => held.delete(id) || realClearTimeout(id);

            window.memberOnboardingCompletionClock = {
              runFor(milliseconds) {
                const target = elapsed + milliseconds;
                for (;;) {
                  const [id, timer] = [...held].filter(([, t]) => t.due <= target).sort(([, a], [, b]) => a.due - b.due)[0] || [];
                  if (!timer) {
                    break;
                  }
                  held.delete(id);
                  elapsed = timer.due;
                  timer.callback(...timer.args);
                }
                elapsed = target;
              },
              resume() {
                Date.now = realNow;
                window.setTimeout = realSetTimeout;
                window.clearTimeout = realClearTimeout;
                held.forEach((timer) => realSetTimeout(timer.callback, timer.due - elapsed, ...timer.args));
                delete window.memberOnboardingCompletionClock;
              },
            };
          })();
        JS
      end

      def prepare_completion_visuals
        page.execute_script(<<~JS)
          // Restore native transitions so the fade can be inspected independently of the clock.
          document.querySelectorAll('style').forEach(style => {
            if (style.textContent.includes('animation-duration: 0s !important;') && style.textContent.includes('scroll-behavior: auto !important;')) {
              style.remove();
            }
          });
          const checklist = document.querySelector('.member-onboarding-checklist');
          new MutationObserver(() => {
            checklist.getAnimations().forEach(animation => {
              if (animation.transitionProperty === 'opacity') {
                animation.pause();
                animation.currentTime = animation.effect.getTiming().duration / 2;
              }
            });
          }).observe(checklist, { attributes: true, attributeFilter: ['class'] });
        JS
      end

      def advance_countdown_animation(milliseconds)
        find(".member-onboarding-checklist__countdown-bar").execute_script(<<~JS, milliseconds)
          const animation = this.getAnimations()[0];
          animation.pause();
          animation.currentTime = arguments[0];
        JS
      end

      def has_countdown_fraction?(fraction)
        has_compact_dismissal_timer? &&
          has_css?(".member-onboarding-checklist__countdown-bar") do |bar|
            bar.evaluate_script(
              "Math.abs(new DOMMatrixReadOnly(getComputedStyle(this).transform).m11 - #{fraction}) < 0.01",
            )
          end
      end

      def has_compact_dismissal_timer?
        has_no_css?(".member-onboarding-checklist__auto-dismiss", visible: :all) &&
          has_css?(".member-onboarding-checklist__completion-actions") do |actions|
            actions.evaluate_script(<<~JS)
              (() => {
                const button = this.querySelector('.member-onboarding-checklist__close').getBoundingClientRect();
                const timer = this.querySelector('.member-onboarding-checklist__countdown').getBoundingClientRect();
                const checklist = this.closest('.member-onboarding-checklist').getBoundingClientRect();
                return Math.abs(timer.left - button.left) < 1 && Math.abs(timer.right - button.right) < 1 && timer.top > button.bottom && timer.height === 2 && timer.width < checklist.width / 2;
              })()
            JS
          end
      end

      def use_rtl_layout
        page.execute_script("document.documentElement.dir = 'rtl'")
      end

      def has_countdown_origin_on_right?
        has_css?(".member-onboarding-checklist__countdown-bar") do |bar|
          bar.evaluate_script(
            "Math.abs(parseFloat(getComputedStyle(this).transformOrigin) - this.clientWidth) < 1",
          )
        end
      end

      def has_stepped_countdown?
        has_css?(".member-onboarding-checklist__countdown-bar") do |bar|
          bar.evaluate_script("this.getAnimations()[0].effect.getTiming().easing === 'steps(3)'")
        end
      end

      def has_fading_checklist?
        has_css?(".member-onboarding-checklist.--dismissing") do |widget|
          widget.evaluate_script(
            "Number(getComputedStyle(this).opacity) > 0 && Number(getComputedStyle(this).opacity) < 1",
          )
        end
      end

      def dismiss_completion_with_paused_clock
        click_button("Dismiss", exact: true)
        advance_completion_clock(10)
      end

      def advance_completion_clock(milliseconds)
        page.execute_script(
          "window.memberOnboardingCompletionClock.runFor(arguments[0])",
          milliseconds,
        )
      end

      def resume_completion_clock
        page.execute_script("window.memberOnboardingCompletionClock?.resume()")
      end

      def close_completion
        resume_completion_clock
        click_button("Dismiss", exact: true)
      end

      def has_completion_summary?
        has_celebration? && has_no_css?(".member-onboarding-checklist__items") &&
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

      def has_aligned_celebration?
        has_css?(".member-onboarding-checklist__celebration") do |message|
          message.evaluate_script(<<~JS)
            (() => {
              const title = document.querySelector('.member-onboarding-checklist__header h2').getBoundingClientRect();
              const padding = parseFloat(getComputedStyle(this).paddingInlineStart);
              return padding > 0 && Math.abs(this.getBoundingClientRect().left + padding - title.left) < 2;
            })()
          JS
        end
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

      def has_responsive_layout?
        has_css?(".member-onboarding-checklist") do |widget|
          widget.evaluate_script(
            "this.getBoundingClientRect().right <= window.innerWidth && document.documentElement.scrollWidth <= window.innerWidth",
          )
        end
      end
    end
  end
end
