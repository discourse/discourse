# frozen_string_literal: true

require "liquid"

class FormTemplate::OutputRenderer
  RENDER_SCORE_LIMIT = 200_000
  ASSIGN_SCORE_LIMIT = 1.megabyte

  SUPPORTED_FILTERS = %w[default join].freeze

  class Context < Liquid::Context
    def evaluate(object)
      value = super
      # Loops materialize ranges before render accounting runs, and answers can set their bounds.
      resource_limits.increment_render_score(value.size) if value.is_a?(Range)
      value
    end

    def invoke(name, input, *arguments)
      FormTemplate::OutputRenderer.validate_filter!(name)
      return super unless name == "join"

      input = [] if input.nil?
      resource_limits.increment_render_score(input.size) if input.is_a?(Array)
      separator = arguments.fetch(0, " ")
      unless arguments.size <= 1 && separator.is_a?(String) && input.is_a?(Array) &&
               input.all?(String)
        raise Liquid::ArgumentError, "join requires a list of strings and a string separator"
      end

      bytes = input.sum(&:bytesize) + [input.size - 1, 0].max * separator.bytesize
      if bytes > resource_limits.render_length_limit
        raise Liquid::MemoryError, "join exceeds output limit"
      end
      input.join(separator)
    end
  end

  # Lax parsing accepts templates that only fail once rendered.
  def self.parse(source)
    template = Liquid::Template.parse(source, error_mode: :strict, line_numbers: true)
    Liquid::ParseTreeVisitor
      .for(template.root)
      .add_callback_for(Liquid::Variable) do |variable|
        variable.filters.each { |name, *| validate_filter!(name) }
        nil
      end
      .visit
    template
  end

  def self.validate_filter!(name)
    if SUPPORTED_FILTERS.exclude?(name)
      raise Liquid::SyntaxError, "Unsupported form template filter: #{name}"
    end
  end

  def self.render(field_values, source, translations: nil)
    return FormTemplate::DefaultRenderer.render(field_values, translations:) if source.blank?

    template = parse(source)
    template.resource_limits.render_length_limit = SiteSetting.max_post_length * 4
    template.resource_limits.render_score_limit = RENDER_SCORE_LIMIT
    template.resource_limits.assign_score_limit = ASSIGN_SCORE_LIMIT
    context =
      Context.build(
        environments: {
          "answers" => field_values.template_answers,
        },
        resource_limits: template.resource_limits,
        rethrow_errors: true,
      )
    template.render!(context)
  rescue Liquid::Error
    raise
  rescue StandardError => e
    raise Liquid::InternalError, e.message
  end
end
