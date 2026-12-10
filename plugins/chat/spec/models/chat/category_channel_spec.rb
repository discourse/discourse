# frozen_string_literal: true

RSpec.describe Chat::CategoryChannel do
  subject(:channel) { Fabricate.build(:category_channel) }

  it_behaves_like "a chat channel model"

  it { is_expected.to delegate_method(:read_restricted?).to(:category) }
  it { is_expected.to delegate_method(:url).to(:chatable).with_prefix }
  it { is_expected.to validate_length_of(:description).is_at_most(500) }
  it { is_expected.to validate_length_of(:slug).is_at_most(100) }
  it { is_expected.to validate_length_of(:chatable_type).is_at_most(100) }
  it { is_expected.to validate_length_of(:type).is_at_most(100) }

  describe "#category_channel?" do
    it "always returns true" do
      expect(channel).to be_a_category_channel
    end
  end

  describe "#public_channel?" do
    it "always returns true" do
      expect(channel).to be_a_public_channel
    end
  end

  describe "#chatable_has_custom_fields?" do
    it "always returns true" do
      expect(channel).to be_a_chatable_has_custom_fields
    end
  end

  describe "#direct_message_channel?" do
    it "always returns false" do
      expect(channel).not_to be_a_direct_message_channel
    end
  end

  describe "#allowed_user_ids" do
    it "returns nothing for public channels" do
      expect(channel.allowed_user_ids).to be_nil
    end

    it "includes only administrators with category access when suppression is enabled" do
      SiteSetting.chat_enabled = true
      SiteSetting.chat_allowed_groups = Group::AUTO_GROUPS[:everyone]
      SiteSetting.suppress_secured_categories_from_admin = true
      group = Fabricate(:group)
      category = Fabricate(:private_category, group: group)
      category.category_groups.update_all(
        permission_type: CategoryGroup.permission_types[:readonly],
      )
      restricted_channel = Fabricate(:category_channel, chatable: category)
      admin = Fabricate(:admin)
      Fabricate(:admin)
      group.add(admin)

      expect(admin.guardian.can_join_chat_channel?(restricted_channel)).to eq(true)
      expect(restricted_channel.allowed_user_ids).to contain_exactly(admin.id)

      SiteSetting.chat_allowed_groups = Fabricate(:group).id
      expect(Chat.allowed_group_ids).to include(Group::AUTO_GROUPS[:admins])
      expect(restricted_channel.allowed_user_ids).to contain_exactly(admin.id)
    end
  end

  describe "#allowed_group_ids" do
    subject(:allowed_group_ids) { channel.allowed_group_ids }

    context "when channel is public" do
      let(:public_category) { Fabricate(:category, read_restricted: false) }
      let(:channel) { Fabricate(:category_channel, chatable: public_category) }

      it "returns nothing" do
        expect(allowed_group_ids).to be_nil
      end
    end

    context "when channel is not public" do
      let(:group) { Fabricate(:group) }
      let(:private_category) { Fabricate(:private_category, group: group) }
      let(:channel) { Fabricate(:category_channel, chatable: private_category) }

      it "returns groups with permission to post in the associated category" do
        readonly_group = Fabricate(:group)
        private_category.category_groups.create!(
          group: readonly_group,
          permission_type: CategoryGroup.permission_types[:readonly],
        )

        expect(allowed_group_ids).to contain_exactly(Group::AUTO_GROUPS[:admins], group.id)
      end

      it "includes explicitly permitted staff groups when administrator access is suppressed" do
        SiteSetting.suppress_secured_categories_from_admin = true
        private_category.category_groups.create!(
          group_id: Group::AUTO_GROUPS[:staff],
          permission_type: CategoryGroup.permission_types[:create_post],
        )

        expect(allowed_group_ids).to contain_exactly(group.id, Group::AUTO_GROUPS[:staff])
      end
    end
  end

  describe "#title" do
    subject(:title) { channel.title(nil) }

    before { channel.name = custom_name }

    context "when 'name' is set" do
      let(:custom_name) { "a custom name" }

      it "returns the name that has been set on the channel" do
        expect(title).to eq(custom_name)
      end
    end

    context "when 'name' is not set" do
      let(:custom_name) { nil }

      it "returns the name from the associated category" do
        expect(title).to eq(channel.category.name)
      end
    end
  end

  describe "#leave" do
    let(:public_category) { Fabricate(:category, read_restricted: false) }
    let(:channel) { Fabricate(:category_channel, chatable: public_category) }

    it "calls #remove" do
      Fabricate(:user_chat_channel_membership, chat_channel: channel)
      user = channel.user_chat_channel_memberships.first.user
      channel.expects(:remove).with(user)
      channel.leave(user)
    end
  end

  describe "slug generation" do
    subject(:channel) { Fabricate(:category_channel) }

    context "when slug is not provided" do
      before { channel.slug = nil }

      it "uses channel name when present" do
        channel.name = "Some Cool Stuff"
        channel.validate!
        expect(channel.slug).to eq("some-cool-stuff")
      end

      it "uses category name when present" do
        channel.name = nil
        channel.category.name = "some category stuff"
        channel.validate!
        expect(channel.slug).to eq("some-category-stuff")
      end

      it "truncates the slug when the name is long" do
        channel.name = "word " * 40
        expect(channel).to be_valid
        expect(channel.slug.length).to be <= Chat::Channel::SLUG_MAX_LENGTH
        expect(channel.slug).to start_with("word-word")
        expect(channel.slug).not_to end_with("-")
      end

      it "leaves the slug blank when a long encoded slug can't be truncated" do
        SiteSetting.slug_generation_method = "encoded"
        channel.name = "测试" * 6
        expect(channel).to be_valid
        expect(channel.slug).to eq("")
      end
    end

    context "when slug is provided" do
      context "when using encoded slug generator" do
        before do
          SiteSetting.slug_generation_method = "encoded"
          channel.slug = "测试"
        end

        after { SiteSetting.slug_generation_method = "ascii" }

        it "creates a slug with the correct escaping" do
          channel.validate!
          expect(channel.slug).to eq("%E6%B5%8B%E8%AF%95")
        end
      end

      context "when slug ends up blank" do
        it "adds a validation error" do
          channel.slug = "-"
          channel.validate
          expect(channel.errors.full_messages).to include("Slug is invalid")
        end

        it "does not add a validation error when autogenerated slug ends up empty" do
          SiteSetting.slug_generation_method = "none"
          channel.update(name: "は無効です", slug: nil)
          expect(channel).to be_valid
          expect(channel.slug).to eq("")
        end
      end

      context "when there is a duplicate slug" do
        fab!(:awesome_channel) { Fabricate(:category_channel, slug: "awesome-channel") }

        it "adds a validation error" do
          channel.slug = "awesome-channel"
          channel.validate
          expect(channel.errors.full_messages.first).to include(
            I18n.t("chat.category_channel.errors.is_already_in_use"),
          )
        end

        it "does not allow setting the slug conflict directly in SQL" do
          expect {
            DB.exec("UPDATE chat_channels SET slug = 'awesome-channel' WHERE id = #{channel.id}")
          }.to raise_error(PG::UniqueViolation)
        end
      end

      context "if SiteSettings.slug_generation_method = ascii" do
        before { SiteSetting.slug_generation_method = "ascii" }

        it "fails if slug contains non-ascii characters" do
          channel.slug = "sem-acentuação"
          channel.validate
          expect(channel.errors.full_messages.first).to match(
            /#{I18n.t("chat.category_channel.errors.slug_contains_non_ascii_chars")}/,
          )
        end
      end
    end
  end
end
