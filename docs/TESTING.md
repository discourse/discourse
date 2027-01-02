# Discourse Developer Testing Guide

Some notes about testing Discourse:

## MailHog

Discourse depends heavily on (sending) email for notifications. We use [MailHog](https://github.com/mailhog/MailHog)
to test emails. It's super convenient!

> MailHog runs a super simple SMTP server which catches any message sent to it to display in a web interface. Run mailhog, set your favourite app to deliver to smtp://127.0.0.1:1025 instead of your default SMTP server, then check out http://127.0.0.1:8025 to see the mail that's arrived so far.

## Testing OmniAuth sign-in without real OAuth apps

To test an OmniAuth provider in development or test, you don't need to register an OAuth app or get past the provider's bot checks. Point the provider at [Mockatoo](https://mockatoo.globalunderdog.com/docs/rails), a hosted mock OAuth provider.

For GitHub, override `client_options` in `Auth::GithubAuthenticator#register_middleware` (`lib/auth/github_authenticator.rb`). Do this only outside production:

```ruby
setup:
  lambda { |env|
    strategy = env["omniauth.strategy"]
    strategy.options[:client_id] = SiteSetting.github_client_id
    strategy.options[:client_secret] = SiteSetting.github_client_secret
    strategy.options[:client_options][:auth_scheme] = :request_body

    if Rails.env.development? || Rails.env.test?
      mockatoo = "https://app.mockatoo.globalunderdog.com/github"
      strategy.options[:client_id] = "mockatoo"
      strategy.options[:client_secret] = "mockatoo-secret"
      strategy.options[:client_options].merge!(
        site: "#{mockatoo}/api/v3",
        authorize_url: "#{mockatoo}/login/oauth/authorize",
        token_url: "#{mockatoo}/login/oauth/access_token",
      )
    end
  },
```

Never enable this in production.

Mockatoo also serves Google (`/google`, `/google/o/oauth2/v2/auth`, `/google/token`) and Facebook (`/facebook/graph`, `/facebook/dialog/oauth`, `/facebook/graph/oauth/access_token`) under the same host. See the [omniauth-rails example](https://github.com/mockatoo/examples/tree/main/omniauth-rails) for a full setup.
