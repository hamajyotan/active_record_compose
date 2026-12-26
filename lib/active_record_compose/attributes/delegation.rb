# frozen_string_literal: true

module ActiveRecordCompose
  module Attributes
    # @private
    class Delegation
      VALID_ATTRIBUTE_NAME = /\A[\p{L}_][\p{L}\p{N}_]*\z/
      private_constant :VALID_ATTRIBUTE_NAME

      # @return [Symbol] The attribute name as symbol
      attr_reader :attribute

      def initialize(attribute:, to:, allow_nil: false)
        unless attribute.is_a?(Symbol) || attribute.is_a?(String)
          raise ArgumentError, "Expected attribute name to be a Symbol or String, got #{attribute.class}"
        end
        unless VALID_ATTRIBUTE_NAME.match?(attribute.to_s)
          raise ArgumentError, "Invalid attribute name: #{attribute.inspect}"
        end

        @attribute = attribute.to_sym
        @to = to.to_sym
        @allow_nil = !!allow_nil

        freeze
      end

      def define_delegated_attribute(klass)
        klass.define_attribute_method(attribute)
        klass.delegate(reader, writer, to:, allow_nil:)
      end

      def undefine_delegated_attribute(klass)
        [ reader, writer ].each do |method_name|
          if klass.method_defined?(method_name, false) || klass.private_method_defined?(method_name, false)
            klass.remove_method(method_name)
          end
        end
      end

      # @return [String] The attribute name as string
      def attribute_name = attribute.to_s

      private

      attr_reader :to, :allow_nil

      def reader = attribute.to_s

      def writer = "#{attribute}="
    end
  end
end
