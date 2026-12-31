# frozen_string_literal: true

RSpec.describe UserField do
  it do
    is_expected.to define_enum_for(:requirement).with_values(%w[optional for_all_users on_signup])
  end

  describe "doesn't validate presence of name if field type is 'confirm'" do
    subject(:confirm_field) { described_class.new(field_type: "confirm") }

    it { is_expected.not_to validate_presence_of :name }
  end

  describe "validates presence of name for other field types" do
    subject(:dropdown_field) { described_class.new(field_type: "dropdown") }

    it { is_expected.to validate_presence_of :name }
  end

  it "sanitizes the description" do
    xss = "<b onmouseover=alert('Wufff!')>click me!</b><script>alert('TEST');</script>"
    user_field = Fabricate(:user_field)

    user_field.update!(description: xss)

    expect(user_field.description).to eq("<b>click me!</b>alert('TEST');")
  end

  it "allows target attribute in the description" do
    link = "<a target=\"_blank\" href=\"/elsewhere\">elsewhere</a>"
    user_field = Fabricate(:user_field)

    user_field.update!(description: link)

    expect(user_field.description).to eq(link)
  end

  it "enqueues index user fields job on save" do
    user_field = Fabricate(:user_field)

    user_field.update!(description: "tomtom")

    expect(
      job_enqueued?(job: Jobs::IndexUserFieldsForSearch, args: { user_field_id: user_field.id }),
    ).to eq(true)
  end

  describe ".cast_number" do
    it "returns integers for whole numbers and floats otherwise" do
      expect(%w[42 -7 1e3 3.14 .5].map { |value| described_class.cast_number(value) }).to eql(
        [42, -7, 1000, 3.14, 0.5],
      )
    end

    it "returns nil for values that aren't finite numbers" do
      expect(
        ["abc", "0x1A", "1_000", "1e999", "", nil, 42].map do |value|
          described_class.cast_number(value)
        end,
      ).to all(be_nil)
    end
  end

  describe "#required?" do
    let(:user_field) { Fabricate(:user_field, requirement:) }

    context "when requirement is optional" do
      let(:requirement) { "optional" }

      it { expect(user_field).not_to be_required }
    end

    context "when requirement is for all users" do
      let(:requirement) { "for_all_users" }

      it { expect(user_field).to be_required }
    end

    context "when requirement is on signup" do
      let(:requirement) { "on_signup" }

      it { expect(user_field).to be_required }
    end
  end

  describe "#accepts_value?" do
    it "accepts only configured options for dropdown and multiselect fields" do
      dropdown = Fabricate(:user_field, field_type: "dropdown")
      dropdown.user_field_options.create!(value: "Engineering")

      multiselect = Fabricate(:user_field, field_type: "multiselect")
      multiselect.user_field_options.create!(value: "Research, Europe")

      expect(dropdown.accepts_value?("Engineering")).to eq(true)
      expect(dropdown.accepts_value?("Staff")).to eq(false)
      expect(dropdown.accepts_value?(["Engineering"])).to eq(false)
      expect(multiselect.accepts_value?("Research, Europe")).to eq(true)
      expect(multiselect.accepts_value?("Europe")).to eq(false)
    end

    it "accepts only finite numbers within max length for number fields" do
      number_field = Fabricate(:user_field, field_type: "number")

      expect(number_field.accepts_value?("42")).to eq(true)
      expect(number_field.accepts_value?("0")).to eq(true)
      expect(number_field.accepts_value?("abc")).to eq(false)
      expect(number_field.accepts_value?("1e999")).to eq(false)
      expect(number_field.accepts_value?("1" * (UserField.max_length + 1))).to eq(false)
    end

    it "accepts strings within max length for text fields" do
      text_field = Fabricate(:user_field, field_type: "text")

      expect(text_field.accepts_value?("Engineering")).to eq(true)
      expect(text_field.accepts_value?("a" * UserField.max_length)).to eq(true)
      expect(text_field.accepts_value?("a" * (UserField.max_length + 1))).to eq(false)
      expect(text_field.accepts_value?(nil)).to eq(false)
    end
  end
end
