# frozen_string_literal: true

require "test_helper"

class ActiveRecordCompose::DelegateAttributeTest < ActiveSupport::TestCase
  class Inner
    include ActiveModel::Model
    include ActiveModel::Attributes

    attribute :x
    attribute :y
    attribute :z
  end

  class Dummy
    include ActiveRecordCompose::Attributes

    def initialize(data)
      @data = data
      super()
    end

    delegate_attribute :x, :y, to: :data

    private

    attr_reader :data
  end

  test "methods of reader and writer are defined" do
    data = Struct.new(:x, :y, :z, keyword_init: true).new
    data.x = "foo"
    object = Dummy.new(data)

    assert { data.x == "foo" }
    assert { object.x == "foo" }

    object.y = "bar"

    assert { data.y == "bar" }
    assert { object.y == "bar" }
  end

  test "definition declared in delegate must be included in attributes" do
    data = Struct.new(:x, :y, :z, keyword_init: true).new
    object = Dummy.new(data)
    object.x = "foo"
    object.y = "bar"

    assert { object.attributes == { "x" => "foo", "y" => "bar" } }
    assert { object.attribute_names == %w[x y] }
    assert { object.class.attribute_names == %w[x y] }
  end

  test "attributes to be transferred must be independent, even if there is an inheritance relationship" do
    data = Struct.new(:x, :y, :z, keyword_init: true).new
    data.x = "foo"
    data.y = "bar"
    data.z = "baz"

    o1 = Dummy.new(data)
    assert { o1.attributes == { "x" => "foo", "y" => "bar" } }
    assert { o1.attribute_names == %w[x y] }
    assert { o1.class.attribute_names == %w[x y] }

    subclass = Class.new(Dummy) do
      delegate_attribute :z, to: :data
    end
    o2 = subclass.new(data)
    assert { o2.attributes == { "x" => "foo", "y" => "bar", "z" => "baz" } }
    assert { o2.attribute_names == %w[x y z] }
    assert { o2.class.attribute_names == %w[x y z] }
  end

  test "Raises ArgumentError if instance variable is directly specified in :to option of delegate_attribute" do
    e =
      assert_raises(ArgumentError) do
        Class.new(ActiveRecordCompose::Model) do
          def initialize(attributes)
            @model = Inner.new
            super(attributes)
          end

          delegate_attribute :x, :y, to: :@model
        end
      end
    assert { e.message == "Instance variables cannot be specified in delegate to. (@model)" }
  end

  test "overriding delegate_attribute with plain attribute in subclass deduplicates attribute_names and uses plain attribute" do
    parent_class = Class.new(ActiveRecordCompose::Model) do
      def initialize(data = Inner.new(x: "delegated"))
        @data = data
        super()
      end

      delegate_attribute :x, to: :data

      private

      attr_reader :data
    end

    child_class = Class.new(parent_class) do
      attribute :x, :string, default: "plain"
    end

    data = Inner.new(x: "delegated")
    model = child_class.new(data)

    assert { child_class.attribute_names == %w[x] }
    assert { model.attribute_names == %w[x] }
    assert { model.x == "plain" }
    assert { model.x? }
    assert { model.attributes == { "x" => "plain" } }

    model.x = "updated"
    assert { model.x == "updated" }
    assert { data.x == "delegated" }
    assert { model.attributes == { "x" => "updated" } }
  end

  test "overriding plain attribute with delegate_attribute in subclass deduplicates attribute_names and uses delegated attribute" do
    parent_class = Class.new(ActiveRecordCompose::Model) do
      def initialize(data = Inner.new(x: "delegated"))
        @data = data
        super()
      end

      attribute :x, :string, default: "plain"

      private

      attr_reader :data
    end

    child_class = Class.new(parent_class) do
      delegate_attribute :x, to: :data
    end

    data = Inner.new(x: "delegated")
    model = child_class.new(data)

    assert { child_class.attribute_names == %w[x] }
    assert { model.attribute_names == %w[x] }
    assert { model.x == "delegated" }
    assert { model.x? }
    assert { model.attributes == { "x" => "delegated" } }

    model.x = "updated"
    assert { model.x == "updated" }
    assert { data.x == "updated" }
    assert { model.attributes == { "x" => "updated" } }
  end

  test "redeclaring a delegated attribute as plain attribute in the same class deduplicates attribute_names and uses plain attribute" do
    klass = Class.new(ActiveRecordCompose::Model) do
      def initialize(data = Inner.new(x: "delegated"))
        @data = data
        super()
      end

      delegate_attribute :x, to: :data
      attribute :x, :string, default: "plain"

      private

      attr_reader :data
    end

    data = Inner.new(x: "delegated")
    model = klass.new(data)

    assert { klass.attribute_names == %w[x] }
    assert { model.attribute_names == %w[x] }
    assert { model.x == "plain" }
    assert { model.x? }
    assert { model.attributes == { "x" => "plain" } }

    model.x = ""
    assert { model.x == "" }
    refute { model.x? }
    assert { data.x == "delegated" }
    assert { model.attributes == { "x" => "" } }
  end

  test "redeclaring a plain attribute as delegated attribute in the same class deduplicates attribute_names and uses delegated attribute" do
    klass = Class.new(ActiveRecordCompose::Model) do
      def initialize(data = Inner.new(x: "delegated"))
        @data = data
        super()
      end

      attribute :x, :string, default: "plain"
      delegate_attribute :x, to: :data

      private

      attr_reader :data
    end

    data = Inner.new(x: "delegated")
    model = klass.new(data)

    assert { klass.attribute_names == %w[x] }
    assert { model.attribute_names == %w[x] }
    assert { model.x == "delegated" }
    assert { model.x? }
    assert { model.attributes == { "x" => "delegated" } }

    model.x = ""
    assert { model.x == "" }
    refute { model.x? }
    assert { data.x == "" }
    assert { model.attributes == { "x" => "" } }
  end

  test "orders delegated attributes after plain attributes in attribute_names and attributes when overriding plain attributes" do
    klass = Class.new(ActiveRecordCompose::Model) do
      def initialize(data = Inner.new(x: "delegated"))
        @data = data
        super()
      end

      attribute :x, :string, default: "plain_x"
      attribute :y, :string, default: "plain_y"
      delegate_attribute :x, to: :data

      private

      attr_reader :data
    end

    model = klass.new

    assert { klass.attribute_names == %w[y x] }
    assert { model.attribute_names == %w[y x] }
    assert { model.attributes.keys == %w[y x] }
    assert { model.attributes == { "y" => "plain_y", "x" => "delegated" } }
  end

  test "calling super() before assigning delegation target does not evaluate the target during super" do
    klass = Class.new(ActiveRecordCompose::Model) do
      def initialize(data)
        super()
        @data = data
      end

      delegate_attribute :x, to: :data

      private

      def data
        raise "delegation target was evaluated before assignment" unless defined?(@data)

        @data
      end
    end

    data = Inner.new(x: "initial")
    model = klass.new(data)

    assert { model.x == "initial" }
    model.x = "updated"
    assert { data.x == "updated" }
    assert { model.attributes == { "x" => "updated" } }
  end

  test "calling super(attributes) with only plain attributes before assigning delegation target does not evaluate the target" do
    klass = Class.new(ActiveRecordCompose::Model) do
      def initialize(data, attributes = {})
        super(attributes)
        @data = data
      end

      attribute :plain, :string
      delegate_attribute :x, to: :data

      private

      def data
        raise "delegation target was evaluated before assignment" unless defined?(@data)

        @data
      end
    end

    data = Inner.new(x: "initial")
    model = klass.new(data, plain: "hello")

    assert { model.plain == "hello" }
    assert { model.x == "initial" }
    assert { model.attributes == { "plain" => "hello", "x" => "initial" } }
  end

  test "attributes does not evaluate default proc of a plain attribute overridden by delegate_attribute" do
    klass = Class.new(ActiveRecordCompose::Model) do
      def initialize(data = Inner.new(x: "delegated"))
        @data = data
        super()
      end

      attribute :x, :string, default: -> { raise "overridden plain default should not be evaluated" }
      attribute :y, :string, default: "plain_y"
      delegate_attribute :x, to: :data

      private

      attr_reader :data
    end

    model = klass.new

    assert { model.attributes == { "y" => "plain_y", "x" => "delegated" } }
  end

  test "calling define_attribute_methods or define_attribute_method on a subclass preserves parent delegate_attribute" do
    parent_class = Class.new(ActiveRecordCompose::Model) do
      def initialize(data = Inner.new(x: "delegated"))
        @data = data
        super()
      end

      delegate_attribute :x, to: :data

      private attr_reader :data
    end

    subclass = Class.new(parent_class) do
      attribute_method_suffix "_custom", parameters: false
      alias_attribute :aliased_x, :x
      define_attribute_methods

      private

      def attribute_custom(attr_name) = "custom:#{public_send(attr_name)}"
    end

    data = Inner.new(x: "initial")
    model = subclass.new(data)

    assert { model.x == "initial" }
    assert { model.x? }
    assert { model.x_custom == "custom:initial" }
    assert { model.aliased_x == "initial" }
    assert { model.attributes == { "x" => "initial" } }

    model.x = "updated"
    assert { model.x == "updated" }
    assert { data.x == "updated" }

    model.aliased_x = "via_alias"
    assert { model.x == "via_alias" }
    assert { data.x == "via_alias" }

    direct_subclass = Class.new(parent_class) do
      define_attribute_method :x
    end
    direct_data = Inner.new(x: "direct")
    direct_model = direct_subclass.new(direct_data)
    assert { direct_model.x == "direct" }
    direct_model.x = "direct_updated"
    assert { direct_data.x == "direct_updated" }

    super_subclass = Class.new(parent_class) do
      define_attribute_methods

      def x = super.upcase
    end
    assert { super_subclass.new(Inner.new(x: "hello")).x == "HELLO" }

    override_subclass = Class.new(parent_class) do
      attribute :x, :string, default: "from_child"
      define_attribute_methods
    end
    override_data = Inner.new(x: "from_parent")
    override_model = override_subclass.new(override_data)
    assert { override_model.x == "from_child" }
    override_model.x = "child_updated"
    assert { override_model.x == "child_updated" }
    assert { override_data.x == "from_parent" }
  end

  test "supports unicode attribute names" do
    unicode_inner_class = Struct.new(:名前)

    klass = Class.new(ActiveRecordCompose::Model) do
      def initialize(unicode_inner)
        @unicode_inner = unicode_inner
        super()
      end

      delegate_attribute :名前, to: :unicode_inner

      private

      attr_reader :unicode_inner
    end

    model = klass.new(unicode_inner_class.new("太郎"))

    assert { model.名前 == "太郎" }
    assert { model.名前? }
  end

  test "raises ArgumentError when attribute name is not a Symbol or String or is invalid" do
    [ nil, 123, true, [] ].each do |invalid_attr|
      e = assert_raises(ArgumentError) do
        Class.new(ActiveRecordCompose::Model) do
          delegate_attribute invalid_attr, to: :data
        end
      end
      assert { e.message == "Expected attribute name to be a Symbol or String, got #{invalid_attr.class}" }
    end

    [ "", :"", "foo bar", :"foo bar", "123", "foo?", "foo=" ].each do |invalid_name|
      e = assert_raises(ArgumentError) do
        Class.new(ActiveRecordCompose::Model) do
          delegate_attribute invalid_name, to: :data
        end
      end
      assert { e.message == "Invalid attribute name: #{invalid_name.inspect}" }
    end
  end

  test "does not partially define delegated attributes when a later attribute name is invalid" do
    klass = Class.new(ActiveRecordCompose::Model)
    assert_raises(ArgumentError) do
      klass.delegate_attribute :x, :"", to: :data
    end

    refute { klass.method_defined?(:x) }
    assert { klass.delegated_attributes.blank? }
  end

  test "raises ArgumentError when :to option is not a Symbol or String" do
    [ nil, 123, true, false, [], {} ].each do |invalid_to|
      e = assert_raises(ArgumentError) do
        Class.new(ActiveRecordCompose::Model) do
          delegate_attribute :x, to: invalid_to
        end
      end
      assert { e.message == "Expected :to option to be a Symbol or String, got #{invalid_to.class}" }
    end

    e = assert_raises(ArgumentError) do
      Class.new(ActiveRecordCompose::Model) do
        delegate_attribute to: nil
      end
    end
    assert { e.message == "Expected :to option to be a Symbol or String, got NilClass" }
  end

  test "attribute overriding a private delegated attribute removes the private delegated methods" do
    klass = Class.new(ActiveRecordCompose::Model) do
      def initialize(data, attributes = {})
        @data = data
        super(attributes)
      end

      delegate_attribute :x, to: :data
      private :x, :x=

      attribute :x, :string, default: "plain_default"

      private

      attr_reader :data
    end

    data = Inner.new(x: "from_data")
    model = klass.new(data)

    assert { model.x == "plain_default" }
    assert { model.attributes == { "x" => "plain_default" } }
    model.x = "updated"
    assert { model.x == "updated" }
    assert { data.x == "from_data" }
  end

  test "attribute overriding a delegated attribute via alias_attribute name removes the conflicting delegation" do
    klass = Class.new(ActiveRecordCompose::Model) do
      def initialize(data, attributes = {})
        @data = data
        super(attributes)
      end

      delegate_attribute :x, to: :data
      alias_attribute :aliased_x, :x
      attribute :aliased_x, :string, default: "plain_default"

      private

      attr_reader :data
    end

    data = Inner.new(x: "from_data")
    model = klass.new(data)

    assert { klass.delegated_attributes.empty? }
    assert { klass.method_defined?(:x) }
    assert { klass.method_defined?(:x=) }
    assert { model.x == "plain_default" }
    assert { model.aliased_x == "plain_default" }
    assert { model.attributes == { "x" => "plain_default" } }
  end

  test "subclass attribute overriding parent delegated attribute via alias_attribute defines target accessors" do
    parent_class = Class.new(ActiveRecordCompose::Model) do
      def initialize(data, attributes = {})
        @data = data
        super(attributes)
      end

      delegate_attribute :x, to: :data
      alias_attribute :aliased_x, :x

      private

      attr_reader :data
    end

    child_class = Class.new(parent_class) do
      attribute :aliased_x, :string, default: "child_plain"
    end

    data = Inner.new(x: "from_data")
    model = child_class.new(data)

    assert { child_class.delegated_attributes.empty? }
    assert { model.x == "child_plain" }
    assert { model.aliased_x == "child_plain" }
    assert { model.attributes == { "x" => "child_plain" } }

    model.x = "updated"
    assert { model.x == "updated" }
    assert { model.attributes == { "x" => "updated" } }
    assert { data.x == "from_data" }
  end

  test "subclass attribute overriding parent delegated attribute preserves user-defined methods on the subclass" do
    parent_class = Class.new(ActiveRecordCompose::Model) do
      def initialize(data, attributes = {})
        @data = data
        super(attributes)
      end

      delegate_attribute :x, to: :data

      private

      attr_reader :data
    end

    child_class = Class.new(parent_class) do
      def x = "custom_from_child"

      attribute :x, :string, default: "child_plain"
    end

    data = Inner.new(x: "from_data")
    model = child_class.new(data)

    assert { child_class.delegated_attributes.empty? }
    assert { model.x == "custom_from_child" }
    assert { model.attributes == { "x" => "child_plain" } }
  end

  test "attribute preserves existing delegation when super raises an error" do
    klass = Class.new(ActiveRecordCompose::Model) do
      def initialize(data, attributes = {})
        @data = data
        super(attributes)
      end

      delegate_attribute :x, to: :data

      private

      attr_reader :data
    end

    assert_raises(ArgumentError) do
      klass.attribute(:x, :nonexistent_type)
    end

    assert { klass.delegated_attributes.map { _1.attribute } == [ :x ] }
    assert { klass.method_defined?(:x) }
    model = klass.new(Inner.new(x: "from_data"))
    assert { model.x == "from_data" }
    assert { model.x? }
  end
end
