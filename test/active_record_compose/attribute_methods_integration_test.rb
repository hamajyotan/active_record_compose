# frozen_string_literal: true

require "test_helper"

class ActiveRecordCompose::AttributeMethodsIntegrationTest < ActiveSupport::TestCase
  Target = Struct.new(:name, keyword_init: true)

  test "attribute_method_suffix declared before delegate_attribute defines real methods" do
    klass = Class.new(ActiveRecordCompose::Model) do
      def initialize(target = Target.new(name: "Alice"))
        @target = target
        super()
      end

      attribute_method_suffix "_present?", parameters: false
      attribute_method_prefix "raw_", parameters: false
      attribute_method_affix prefix: "wrapped_", suffix: "_val", parameters: false

      attribute :plain, :string, default: "hello"
      delegate_attribute :name, to: :target

      private

      attr_reader :target

      def attribute_present?(attr_name) = public_send(attr_name).present?
      def raw_attribute(attr_name) = public_send(attr_name)
      def wrapped_attribute_val(attr_name) = "[#{public_send(attr_name)}]"
    end

    assert { klass.method_defined?(:plain_present?) }
    assert { klass.method_defined?(:name_present?) }
    assert { klass.method_defined?(:raw_name) }
    assert { klass.method_defined?(:wrapped_name_val) }

    model = klass.new(Target.new(name: "Alice"))
    model.define_singleton_method(:method_missing) { |name, *| raise "method_missing called for #{name}" }

    assert { model.plain_present? }
    assert { model.name_present? }
    assert { model.raw_name == "Alice" }
    assert { model.wrapped_name_val == "[Alice]" }
  end

  test "define_attribute_methods without arguments defines methods for both plain and delegated attributes" do
    klass = Class.new(ActiveRecordCompose::Model) do
      def initialize(target = Target.new(name: "Alice"))
        @target = target
        super()
      end

      attribute :plain, :string, default: "hello"
      delegate_attribute :name, to: :target

      attribute_method_suffix "_label", parameters: false
      define_attribute_methods

      private

      attr_reader :target

      def attribute_label(attr_name) = "#{attr_name}=#{public_send(attr_name)}"
    end

    assert { klass.method_defined?(:plain?) }
    assert { klass.method_defined?(:name?) }
    assert { klass.method_defined?(:plain_label) }
    assert { klass.method_defined?(:name_label) }

    model = klass.new(Target.new(name: "Alice"))
    model.define_singleton_method(:method_missing) { |name, *| raise "method_missing called for #{name}" }

    assert { model.plain_label == "plain=hello" }
    assert { model.name_label == "name=Alice" }
    assert { model.name? }
  end

  test "overriding between attribute and delegate_attribute preserves defined suffix methods" do
    klass = Class.new(ActiveRecordCompose::Model) do
      def initialize(target = Target.new(name: "delegated"))
        @target = target
        super()
      end

      attribute_method_suffix "_tag", parameters: false

      delegate_attribute :name, to: :target
      attribute :name, :string, default: "plain"

      private

      attr_reader :target

      def attribute_tag(attr_name) = "<#{public_send(attr_name)}>"
    end

    assert { klass.method_defined?(:name?) }
    assert { klass.method_defined?(:name_tag) }

    model = klass.new(Target.new(name: "delegated"))
    model.define_singleton_method(:method_missing) { |name, *| raise "method_missing called for #{name}" }

    assert { model.name_tag == "<plain>" }
    assert { model.name? }
  end
end
