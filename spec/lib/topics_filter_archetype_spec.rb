# frozen_string_literal: true

RSpec.describe TopicsFilter do
  fab!(:user)

  describe ".option_info for archetype filtering" do
    it "offers both archetypes to authenticated users" do
      options = described_class.option_info(user.guardian).index_by { |option| option[:name] }

      expect(options).to include("archetype:", "archetype:regular", "archetype:private_message")

      expect(options.fetch("archetype:")[:chip_merge]).to eq(mode: "any")
    end

    it "does not offer personal message discovery to anonymous users" do
      names = described_class.option_info(Guardian.new).map { |option| option[:name] }

      expect(names).to include("archetype:", "archetype:regular")
      expect(names).not_to include("archetype:private_message")
    end
  end
end
