# frozen_string_literal: true

RSpec.describe DiscourseDataExplorer::Parameter do
  def param(identifier, type, default, nullable)
    described_class.new(identifier, type, default, nullable)
  end

  describe ".cast_to_ruby" do
    it "returns nil for nullable blank string" do
      expect(param("param123", :string, nil, true).cast_to_ruby("")).to eq(nil)
    end

    it "raises error for not-nullable blank string" do
      expect { param("param123", :string, nil, false).cast_to_ruby("") }.to raise_error(
        DiscourseDataExplorer::ValidationError,
      )
    end

    describe "double type" do
      let!(:double_param) { param("double", :double, nil, false) }

      it "raises an error if not a double" do
        expect { double_param.cast_to_ruby("abcd") }.to raise_error(
          DiscourseDataExplorer::ValidationError,
        )
      end

      it "returns the float number if it can be a valid double" do
        expect(double_param.cast_to_ruby("3.14")).to eq(3.14)
        expect(double_param.cast_to_ruby(".314")).to eq(0.314)
        expect(double_param.cast_to_ruby("1")).to eq(1.0)
        expect(double_param.cast_to_ruby("Inf")).to eq(Float::INFINITY)
        expect(double_param.cast_to_ruby("-Infinity")).to eq(-Float::INFINITY)
        expect(double_param.cast_to_ruby("-NaN").nan?).to eq(true)
        expect(double_param.cast_to_ruby("NaN").nan?).to eq(true)
      end
    end

    describe "post_id type" do
      fab!(:post)

      context "when the value provided is a post share URL" do
        it "returns the found post id" do
          expect(param("post_id", :post_id, nil, false).cast_to_ruby(post.url)).to eq(post.id)
        end

        it "returns the found post id when there is a share user param" do
          expect(
            param("post_id", :post_id, nil, false).cast_to_ruby(
              "#{post.url}?u=#{post.user.username}",
            ),
          ).to eq(post.id)
        end

        it "returns the found post id when no post number is provided" do
          expect(
            param("post_id", :post_id, nil, false).cast_to_ruby("#{post.url(share_url: true)}"),
          ).to eq(post.id)
        end

        it "raises an error if no such post exists" do
          post.destroy
          expect { param("post_id", :post_id, nil, false).cast_to_ruby(post.url) }.to raise_error(
            DiscourseDataExplorer::ValidationError,
          )
        end
      end

      context "when the value provided is an integer" do
        it "raises an error if no such post exists" do
          expect { param("post_id", :post_id, nil, false).cast_to_ruby("-999") }.to raise_error(
            DiscourseDataExplorer::ValidationError,
          )
        end

        it "returns the post id if the post exists" do
          expect(param("post_id", :post_id, nil, false).cast_to_ruby(post.id.to_s)).to eq(post.id)
        end
      end
    end

    describe "group_id type" do
      fab!(:group)

      context "when the value provided is an integer" do
        it "raises an error if no such group exists" do
          expect { param("group_id", :group_id, nil, false).cast_to_ruby("-999") }.to raise_error(
            DiscourseDataExplorer::ValidationError,
          )
        end

        it "returns the group id if the group exists" do
          expect(param("group_id", :group_id, nil, false).cast_to_ruby(group.id.to_s)).to eq(
            group.id,
          )
        end
      end
    end

    describe "user_id type" do
      fab!(:user)
      fab!(:moderator)

      it "raises an error if no such user exists" do
        expect {
          param("user_id", :user_id, nil, false).cast_to_ruby("user_not_exist")
        }.to raise_error(DiscourseDataExplorer::ValidationError)
        expect {
          param("user_id", :user_id, nil, false).cast_to_ruby("user_not_exist@fake.email")
        }.to raise_error(DiscourseDataExplorer::ValidationError)
      end

      it "returns the user id if the user exists" do
        expect(param("user_id", :user_id, nil, false).cast_to_ruby(user.username)).to eq(user.id)
        expect(param("user_id", :user_id, nil, false).cast_to_ruby(user.email)).to eq(user.id)
      end

      it "returns the user id for an email address when the runner can see emails" do
        SiteSetting.moderators_view_emails = true

        user_id =
          param("user_id", :user_id, nil, false).cast_to_ruby(user.email, current_user: moderator)

        expect(user_id).to eq(user.id)
      end

      it "raises an error for an email address when the runner cannot see emails" do
        SiteSetting.moderators_view_emails = false

        expect {
          param("user_id", :user_id, nil, false).cast_to_ruby(user.email, current_user: moderator)
        }.to raise_error(DiscourseDataExplorer::ValidationError)
      end

      it "returns the user id for a username when the runner cannot see emails" do
        SiteSetting.moderators_view_emails = false

        user_id =
          param("user_id", :user_id, nil, false).cast_to_ruby(
            user.username,
            current_user: moderator,
          )

        expect(user_id).to eq(user.id)
      end
    end

    describe "default value" do
      fab!(:user)

      it "is treated as missing when it contains an email address the runner cannot see" do
        user_param = param("user_id", :user_id, user.email, false)

        expect { user_param.cast_to_ruby(nil, current_user: Fabricate(:user)) }.to raise_error(
          DiscourseDataExplorer::ValidationError,
          "Missing parameter user_id of type user_id",
        )
      end
    end

    describe "user_list type" do
      fab!(:user)
      fab!(:other_user, :user)

      let(:user_list_param) { param("users", :user_list, nil, false) }

      it "returns a user id for each entry in the order given" do
        value = "#{other_user.email},#{user.username},#{other_user.username}"

        user_ids = user_list_param.cast_to_ruby(value)

        expect(user_ids).to eq([other_user.id, user.id, other_user.id])
      end

      it "raises an error naming the entry that matches no user" do
        expect { user_list_param.cast_to_ruby("#{user.username},user_not_exist") }.to raise_error(
          DiscourseDataExplorer::ValidationError,
          /The user named user_not_exist was not found/,
        )
      end

      it "raises an error for an email address when the runner cannot see emails" do
        value = "#{other_user.username},#{user.email}"

        expect {
          user_list_param.cast_to_ruby(value, current_user: Fabricate(:user))
        }.to raise_error(DiscourseDataExplorer::ValidationError)
      end
    end

    describe "current_user_id type" do
      fab!(:user)
      let(:current_user_param) { param("me", :current_user_id, nil, false) }

      it "returns the current user's id, ignoring user-provided values" do
        expect(current_user_param.cast_to_ruby(nil, current_user: user)).to eq(user.id)
        expect(current_user_param.cast_to_ruby("999999", current_user: user)).to eq(user.id)
      end

      it "raises an error when not nullable and no current user" do
        expect { current_user_param.cast_to_ruby(nil, {}) }.to raise_error(
          DiscourseDataExplorer::ValidationError,
          /requires a logged in user/,
        )
      end

      it "returns nil when nullable and no current user" do
        nullable_param = param("me", :current_user_id, nil, true)
        expect(nullable_param.cast_to_ruby(nil, {})).to eq(nil)
      end
    end
  end

  describe "#to_hash" do
    fab!(:user)
    fab!(:other_user, :user)

    it "leaves out a default containing an email address when the viewer cannot see emails" do
      default = "#{other_user.username},#{user.email}"
      user_list_param = param("users", :user_list, default, false)

      result = user_list_param.to_hash(guardian: Fabricate(:user).guardian)

      expect(result[:default]).to eq(nil)
    end

    it "includes a default containing an email address when the viewer can see emails" do
      user_param = param("user_id", :user_id, user.email, false)

      result = user_param.to_hash(guardian: Fabricate(:admin).guardian)

      expect(result[:default]).to eq(user.email)
    end

    it "includes a username default when the viewer cannot see emails" do
      user_param = param("user_id", :user_id, user.username, false)

      result = user_param.to_hash(guardian: Fabricate(:user).guardian)

      expect(result[:default]).to eq(user.username)
    end

    it "includes a string default containing @ when the viewer cannot see emails" do
      string_param = param("pattern", :string, "%@example.com", false)

      result = string_param.to_hash(guardian: Fabricate(:user).guardian)

      expect(result[:default]).to eq("%@example.com")
    end
  end

  describe ".create_from_sql" do
    it "does not validate the default value" do
      TEST_SQL = <<~SQL
        -- [params]
        -- user_id      :user_id = user_not_exists
        -- post_id      :post_id = /t/should-not-exist/33554432/1
        -- topic_id     :topic_id = /t/should-not-exist/2147483646
        -- category_id  :category_id = category_not_exists
        -- group_id     :group_id = group_not_exists
        -- group_list   :group_list = group_not_exists1,group_not_exists1
        -- user_list    :mul_users = user_not_exists1,user_not_exists2
        SELECT 1
      SQL

      expect(described_class.create_from_sql(TEST_SQL).length).to eq(7)
    end
  end
end
