# frozen_string_literal: true

class ActionDispatch::Session::DiscourseCookieStore < ActionDispatch::Session::CookieStore
  def initialize(app, options = {})
    super(app, options)
  end

  # By default, Rack/Rails will include the session cookie in every response,
  # even if its content hasn't changed. This makes race conditions very likely when
  # multiple requests are made in parallel
  def commit_session?(request, session, options)
    super(request, session, options) && session_has_changed?(request, session)
  end

  private

  def set_cookie(request, session_id, cookie)
    if Hash === cookie
      cookie[:secure] = true if SiteSetting.force_https
      unless SiteSetting.same_site_cookies == "Disabled"
        cookie[:same_site] = SiteSetting.same_site_cookies
      end
    end
    cookie_jar(request)[@key] = cookie
  end

  def session_has_changed?(request, session)
    original_session = request_cookie_session(request) || load_session(request).last
    original_session != session.to_hash
  end

  def request_cookie_session(request)
    data = get_cookie(request)
    data.stringify_keys if data.is_a?(Hash)
  end
end
