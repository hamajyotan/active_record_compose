# frozen_string_literal: true

require "test_helper"

class ActiveRecordCompose::ModelAttributeQueryTest < ActiveSupport::TestCase
  class ComposedModel < ActiveRecordCompose::Model
    def initialize(attributes = {})
      @account = Account.new
      @profile = account.build_profile
      super(attributes)
      models << account << profile
      self.attributes_method_calls = 0
    end

    attribute :foo
    attribute :bar
    attribute :baz
    attribute :qux
    delegate_attribute :name, :email, to: :account
    delegate_attribute :firstname, :lastname, :age, to: :profile

    attr_accessor :without_attribute, :attributes_method_calls

    def attributes
      self.attributes_method_calls += 1
      super
    end

    private

    attr_reader :account, :profile
  end

  test "Methods with the suffix `?` are defined for each method declared as an attribute." do
    model = ComposedModel.new

    assert { model.respond_to?(:foo?) }
    assert { model.respond_to?(:bar?) }
    assert { model.respond_to?(:baz?) }
    assert { model.respond_to?(:qux?) }
    assert { model.respond_to?(:name?) }
    assert { model.respond_to?(:email?) }
    assert { model.respond_to?(:firstname?) }
    assert { model.respond_to?(:lastname?) }
    assert { model.respond_to?(:age?) }
  end

  test "Accessor methods that are not attributes do not have corresponding methods with a `?` suffix defined." do
    model = ComposedModel.new

    refute { model.respond_to?(:without_attribute?) }
  end

  test "If the value of the attribute is true, the query method returns true." do
    assert { ComposedModel.new(foo: true).foo? }
  end

  test "If the value of the attribute is false, the query method returns false." do
    refute { ComposedModel.new(foo: false).foo? }
  end

  test "If the value of the attribute is nil, the query method returns false." do
    refute { ComposedModel.new(foo: nil).foo? }
  end

  test "Returns true if a value has been provided for the attribute." do
    model = ComposedModel.new(foo: "Alice", bar: "", baz: [ 1 ], qux: [])

    assert { model.foo? }
    refute { model.bar? }
    assert { model.baz? }
    refute { model.qux? }
  end

  test "If the value of the attribute is a number, it returns true when the value is non-zero." do
    model = ComposedModel.new(foo: 123, bar: 0, baz: 456.7, qux: 0.0)

    assert { model.foo? }
    refute { model.bar? }
    assert { model.baz? }
    refute { model.qux? }
  end

  test "attribute method is defined so that `#attributes` are not evaluated each time the query method is executed" do
    model = ComposedModel.new(foo: 123, bar: 0, baz: 456.7, qux: 0.0)

    assert_no_changes -> { model.attributes_method_calls } do
      model.foo?
      model.bar?
      model.qux?
      model.name?
      model.email?
    end
  end

  test "query methods are defined directly rather than resolved via method_missing" do
    assert { ComposedModel.method_defined?(:foo?) }
    assert { ComposedModel.method_defined?(:bar?) }
    assert { ComposedModel.method_defined?(:baz?) }
    assert { ComposedModel.method_defined?(:qux?) }
    assert { ComposedModel.method_defined?(:name?) }
    assert { ComposedModel.method_defined?(:email?) }
    assert { ComposedModel.method_defined?(:firstname?) }
    assert { ComposedModel.method_defined?(:lastname?) }
    assert { ComposedModel.method_defined?(:age?) }

    model = ComposedModel.new(foo: "Alice", name: "Bob")
    model.define_singleton_method(:method_missing) { |name, *| raise "method_missing called for #{name}" }

    assert { model.foo? }
    assert { model.name? }
  end

  test "declaring an attribute named :query does not collide with attribute predicate evaluation" do
    plain_class = Class.new(ActiveRecordCompose::Model) do
      attribute :query, :string
      attribute :name, :string
    end

    plain = plain_class.new(query: "search", name: "Alice")
    assert { plain.query? }
    assert { plain.name? }
    plain.query = ""
    refute { plain.query? }
    assert { plain.name? }

    target_class = Struct.new(:query, keyword_init: true)
    delegated_class = Class.new(ActiveRecordCompose::Model) do
      def initialize(target, attributes = {})
        @target = target
        super(attributes)
      end

      delegate_attribute :query, to: :target
      attribute :name, :string

      private

      attr_reader :target
    end

    delegated = delegated_class.new(target_class.new(query: "keyword"), name: "Bob")
    assert { delegated.query? }
    assert { delegated.name? }

    aliased_class = Class.new(ActiveRecordCompose::Model) do
      attribute :keyword, :string
      attribute :name, :string
      alias_attribute :query, :keyword
    end

    aliased = aliased_class.new(keyword: "term", name: "Carol")
    assert { aliased.query? }
    assert { aliased.name? }
  end
end
