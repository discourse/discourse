# frozen_string_literal: true

describe EmailToken, ".confirm" do
  self.use_transactional_tests = false

  it "serializes link and code verification while the earlier password is removed" do
    user = Fabricate(:user, active: false)
    token = Fabricate(:email_token, user:, scope: EmailToken.scopes[:email_login])
    login_code = EmailLoginCode.generate!(email: user.email)
    redeemer = EmailLoginCode::Redeem
    password_id = user.user_password.id
    invalidating = Queue.new
    release_link = Queue.new
    outcomes = Queue.new
    threads = []
    pool = ActiveRecord::Base.connection_pool
    pause_invalidation =
      lambda do |password|
        if password.id == password_id
          invalidating << true
          raise "Timed out waiting to finish verification" unless release_link.pop(timeout: 10)
        end
      end

    UserPassword.set_callback(:destroy, :after, pause_invalidation)
    pool.release_connection
    begin
      threads << Thread.new do
        pool.with_connection do
          outcomes << EmailToken.confirm(
            token.token,
            scope: EmailToken.scopes[:email_login],
            invalidate_unverified_password: true,
          )
        end
      rescue => error
        outcomes << error
      end
      expect(invalidating.pop(timeout: 5)).to eq(true)

      threads << Thread.new do
        pool.with_connection do |connection|
          connection.execute("SET lock_timeout = '50ms'")
          result =
            redeemer.call(
              params: {
                email: user.email,
                code: login_code.code,
              },
              ip_address: "127.0.0.1",
            )
          outcomes << result[:user]
        ensure
          connection.execute("SET lock_timeout = DEFAULT")
        end
      rescue => error
        outcomes << error
      end
      expect(outcomes.pop(timeout: 5)).to be_a(ActiveRecord::LockWaitTimeout)
    ensure
      release_link << true
      threads.each do |thread|
        thread.kill unless thread.join(10)
        thread.join
      end
      UserPassword.skip_callback(:destroy, :after, pause_invalidation)
    end

    expect(outcomes.pop(timeout: 1)).to be_a(User)
    expect(user.reload).to be_active
    expect(user.confirm_password?("myawesomepassword")).to eq(false)
    expect(login_code.reload.consumed_at).to be_nil
    result =
      redeemer.call(params: { email: user.email, code: login_code.code }, ip_address: "127.0.0.1")
    expect(result[:user]).to eq(user)
    expect(login_code.reload.consumed_at).to be_present
  ensure
    login_code&.destroy!
    UserHistory.where(target_user_id: user.id).delete_all if user
    user&.destroy!
  end
end
