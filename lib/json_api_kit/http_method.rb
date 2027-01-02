# frozen_string_literal: true

module JsonApiKit
  class HttpMethod < Data.define(:name)
    Unsupported = Class.new(StandardError)

    class << self
      def from_verb(verb)
        methods = verb.to_s.split("|").map { new(it) }
        if methods.empty? || methods.any? { !it.supported? }
          raise Unsupported, "unsupported HTTP method #{verb.inspect}."
        end
        methods.freeze
      end

      def for(value)
        case value
        when self
          value
        else
          new(value)
        end
      end
    end

    def initialize(name:)
      super(name: name.to_s.upcase.freeze)
    end

    def to_s = name

    def supported? = SUPPORTED.include?(self)

    def get? = self == GET

    def post? = self == POST

    def patch? = self == PATCH

    def delete? = self == DELETE

    GET = new("GET")
    POST = new("POST")
    PATCH = new("PATCH")
    DELETE = new("DELETE")
    SUPPORTED = [GET, POST, PATCH, DELETE].freeze
    private_constant :SUPPORTED
  end
end
