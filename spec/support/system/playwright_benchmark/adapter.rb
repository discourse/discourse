# frozen_string_literal: true

module BenchmarkPlaywright
  class Driver < Capybara::Playwright::Driver
    alias_method :with_browser_page, :with_playwright_page
  end

  class Touchscreen
    def initialize(page, touchscreen)
      @page = page
      @touchscreen = touchscreen
    end

    def tap_point(x, y)
      @touchscreen.tap_point(x, y)
    end

    def drag(from:, to:)
      session = @page.context.new_cdp_session(@page)
      session.send_message("Input.dispatchTouchEvent", params: { type: "touchStart", touchPoints: [from] })
      touching = true
      session.send_message("Input.dispatchTouchEvent", params: { type: "touchMove", touchPoints: [to] })
      yield if block_given?
    ensure
      begin
        session.send_message("Input.dispatchTouchEvent", params: { type: "touchEnd", touchPoints: [] }) if touching
      ensure
        session&.detach
      end
    end
  end

  module Page
    def override_timezone(timezone)
      session = (@benchmark_timezone_session ||= context.new_cdp_session(self))
      session.send_message("Emulation.setTimezoneOverride", params: { timezoneId: timezone })
    end

    def settled
      result = Capybara.current_session.evaluate_client_settled(Capybara.default_max_wait_time * 1000)
      raise result if result.is_a?(String)
    end

    def touchscreen
      Touchscreen.new(self, super)
    end
  end

  module Helpers
    def sign_in(user)
      response =
        visit File.join(
                GlobalSetting.relative_url_root || "",
                "/session/#{user.encoded_username}/become.json?redirect=false",
              )
      message = "Signed in to #{user.username} successfully"

      if response.is_a?(Playwright::Response)
        # This endpoint serves plain text, so its body is the document's content.
        expect(response.text.force_encoding(Encoding::UTF_8)).to eq(message)
        expect(response.status).to eq(200)
      else
        expect(page).to have_content(message)
      end
    end

    def wait_until_hidden(element)
      element.with_playwright_element_handle do |handle|
        handle.wait_for_element_state("hidden")
      rescue Playwright::Error => error
        raise unless detached_element_error?(error)
      end
    end

    def with_dom_retry(timeout: Capybara.default_max_wait_time)
      deadline = Time.current + timeout.seconds
      begin
        yield
      rescue Playwright::Error => error
        retry if detached_element_error?(error) && Time.current < deadline
        raise
      end
    end

    def detached_element_error?(error)
      error.is_a?(Playwright::Error) && error.message.include?("Element is not attached to the DOM")
    end
  end
end

Playwright::Page.prepend(BenchmarkPlaywright::Page)
SystemHelpers.prepend(BenchmarkPlaywright::Helpers)
