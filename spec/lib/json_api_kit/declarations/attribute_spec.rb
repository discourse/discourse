# frozen_string_literal: true

RSpec.describe JsonApiKit::Declarations::Attribute do
  subject(:attribute) { described_class.new(:title) }

  fab!(:topic) { Fabricate(:topic, title: "A field rendered from a record") }

  describe ".new" do
    subject(:attribute) { described_class.new(:title, type, **options) }

    let(:type) { :string }
    let(:options) { { writable: true } }

    context "when a writable attribute has no type" do
      let(:type) { nil }

      it "requires a type" do
        expect { attribute }.to raise_error(ArgumentError, /title.*type/)
      end
    end

    context "when the type is unknown" do
      let(:type) { :unknown }

      it "refuses the declaration" do
        expect { attribute }.to raise_error(ArgumentError, /Unknown type/)
      end
    end

    context "when writability is not a boolean" do
      let(:options) { super().merge(writable: "false") }

      it "requires a boolean" do
        expect { attribute }.to raise_error(ArgumentError, /writable.*true or false/)
      end
    end

    context "when nullability is not a boolean" do
      let(:options) { super().merge(nullable: "true") }

      it "requires a boolean" do
        expect { attribute }.to raise_error(ArgumentError, /nullable.*true or false/)
      end
    end

    context "when type resolution fails" do
      let(:type) { :string }
      let(:options) { { writeable: true } }

      it "prefixes the error with the attribute name" do
        expect { attribute }.to raise_error(ArgumentError, /title:.*writeable/i)
      end
    end

    context "when type options are supplied" do
      let(:type) { :array }
      let(:options) { super().merge(element_type: :string) }

      it "forwards the type and options to ActiveSupportTypeExtensions.type" do
        expect(attribute.type).to be_a(ActiveSupportTypeExtensions::Array).and have_attributes(
                element_type: an_instance_of(ActiveModel::Type::String),
              )
      end
    end
  end

  describe "#type" do
    subject(:type) { attribute.type }

    it "leaves the type unspecified" do
      expect(type).to be_nil
    end
  end

  describe "#writable?" do
    it "defaults to read-only" do
      expect(attribute).not_to be_writable
    end
  end

  describe "#nullable?" do
    it "defaults to non-nullable" do
      expect(attribute).not_to be_nullable
    end

    context "when declared nullable" do
      subject(:attribute) { described_class.new(:title, :string, nullable: true) }

      it { is_expected.to be_nullable }
    end
  end

  describe "#always_readable?" do
    it { is_expected.to be_always_readable }

    context "when declared with a readable rule" do
      subject(:attribute) { described_class.new(:title, :string, readable: :is_admin?.to_proc) }

      it { is_expected.not_to be_always_readable }
    end
  end

  describe "#name" do
    subject(:name) { attribute.name }

    it "returns the name the field goes out under" do
      expect(name).to eq("title")
    end
  end

  describe "#value_for" do
    subject(:value) { attribute.value_for(topic) }

    it "returns what the record holds under that name" do
      expect(value).to eq(topic.title)
    end

    context "when the attribute declares a value of its own" do
      subject(:attribute) { described_class.new(:slug) { |record| record.title.parameterize } }

      it "returns what that declaration makes of the record" do
        expect(value).to eq("a-field-rendered-from-a-record")
      end
    end
  end
end
