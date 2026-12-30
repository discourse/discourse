# frozen_string_literal: true

describe DiscourseAutomation::Field do
  describe ".resolve_metadata" do
    it "fails closed for legacy username-only identity bindings" do
      Fabricate(:user, username: "reclaimed_user")

      array_metadata =
        described_class.resolve_metadata(
          "users",
          { "value" => %w[reclaimed_user alerts@example.com] },
        )
      scalar_metadata = described_class.resolve_metadata("user", { "value" => "reclaimed_user" })

      expect(array_metadata).to include(
        "value" => ["alerts@example.com"],
        "user_ids" => [0],
        "unresolved" => ["reclaimed_user"],
      )
      expect(scalar_metadata).to eq("unresolved" => "reclaimed_user")
    end
  end

  describe "post field" do
    DiscourseAutomation::Scriptable.add("test_post_field") { field :foo, component: :post }

    fab!(:automation) { Fabricate(:automation, script: "test_post_field") }

    it "works with an empty value" do
      field =
        DiscourseAutomation::Field.create(automation: automation, component: "post", name: "foo")
      expect(field).to be_valid
    end

    it "works with a text value" do
      field =
        DiscourseAutomation::Field.create(
          automation: automation,
          component: "post",
          name: "foo",
          metadata: {
            value: "foo",
          },
        )
      expect(field).to be_valid
    end

    it "doesn’t work with an object value" do
      field =
        DiscourseAutomation::Field.create(
          automation: automation,
          component: "post",
          name: "foo",
          metadata: {
            value: {
              x: 1,
            },
          },
        )
      expect(field).to_not be_valid
    end
  end

  describe "period field" do
    DiscourseAutomation::Scriptable.add("test_period_field") { field :foo, component: :period }

    fab!(:automation) { Fabricate(:automation, script: "test_period_field") }

    it "works with an object value" do
      value = { interval: "2", frequency: "day" }
      field =
        DiscourseAutomation::Field.create(
          automation: automation,
          component: "period",
          name: "foo",
          metadata: {
            value: value,
          },
        )
      expect(field).to be_valid
    end
  end

  describe "choices field" do
    DiscourseAutomation::Scriptable.add("test_choices_field") { field :foo, component: :choices }

    fab!(:automation) { Fabricate(:automation, script: "test_choices_field") }

    it "works with a string value" do
      field =
        DiscourseAutomation::Field.create(
          automation: automation,
          component: "choices",
          name: "foo",
          metadata: {
            value: "some text",
          },
        )
      expect(field).to be_valid
    end

    it "works with an integer value" do
      field =
        DiscourseAutomation::Field.create(
          automation: automation,
          component: "choices",
          name: "foo",
          metadata: {
            value: 21,
          },
        )
      expect(field).to be_valid
    end

    it "does work with an array value" do
      # this is legit for multiselect choices
      field =
        DiscourseAutomation::Field.create(
          automation: automation,
          component: "choices",
          name: "foo",
          metadata: {
            value: [1, 2, 3],
          },
        )
      expect(field).to be_valid
    end

    it "works with a nil value" do
      field =
        DiscourseAutomation::Field.create(
          automation: automation,
          component: "choices",
          name: "foo",
          metadata: {
            value: nil,
          },
        )
      expect(field).to be_valid
    end
  end
end
