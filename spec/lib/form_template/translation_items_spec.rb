# frozen_string_literal: true

describe FormTemplate::TranslationItems do
  it "lists the name and the texts each field type displays, with choices keyed like the browser" do
    tag_group = Fabricate(:tag_group, name: "Products")
    template = Fabricate(:form_template, name: "Bug report", template: <<~YAML)
      - type: dropdown
        id: 1.0
        attributes:
          label: Threshold
          placeholder: Not shown by dropdowns
          none_label: Select one
        choices: [0.0000001, 2.0, 2, .inf, Low]
      - type: tag-chooser
        id: product
        tag_group: #{tag_group.name}
        attributes:
          label: Product
      - type: checkbox
        id: agree
        attributes:
          label: " "
          description: I agree
    YAML

    items = described_class.new(template).map { |i| [i.field_id, i.attribute, i.choice, i.source] }

    expect(items).to eq(
      [
        [nil, "name", nil, "Bug report"],
        ["1", "label", nil, "Threshold"],
        ["1", "none_label", nil, "Select one"],
        %w[1 choice 1e-7 1e-7],
        %w[1 choice 2 2],
        %w[1 choice Low Low],
        ["product", "label", nil, "Product"],
        %w[agree description] + [nil, "I agree"],
      ],
    )
  end
end
