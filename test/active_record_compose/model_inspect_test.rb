# frozen_string_literal: true

require "pp"
require "stringio"
require "test_helper"
require "active_support/core_ext/time"

class ActiveRecordCompose::ModelInspectTest < ActiveSupport::TestCase
  test "returns an ActiveRecord model-like #inspect" do
    klass =
      Class.new(ActiveRecordCompose::Model) do
        def self.to_s = "Klass"

        def initialize(account = Account.new)
          @account = account
          super()
          models << account
        end

        delegate_attribute :name, :email, :created_at, to: :account

        private attr_reader :account
      end

    account = Account.create!(name: "alice", email: "alice@example.com")
    model = klass.new(account)

    model.name = "1234567890" * 10
    model.created_at = Time.new(2025, 1, 2, 3, 4, 5, in: "-0800")

    expected =
      '#<Klass name: "12345678901234567890123456789012345678901234567890...", email: "alice@example.com", created_at: "2025-01-02 03:04:05.000000000 -0800">'
    assert { model.inspect == expected }

    assert_pretty_inspect(model, <<~PRETTY_INSPECT)
      #{Kernel.instance_method(:to_s).bind_call(model).chop}
       name: "12345678901234567890123456789012345678901234567890...",
       email: "alice@example.com",
       created_at: "2025-01-02 03:04:05.000000000 -0800">
    PRETTY_INSPECT
  end

  test "The attributes specified in `.filter_attributes` are masked." do
    klass =
      Class.new(ActiveRecordCompose::Model) do
        def self.to_s = "Klass"

        attribute :email, :string
        attribute :password, :string

        self.filter_attributes += %i[password]
      end
    model = klass.new(email: "alice@example.com", password: "Secret")

    assert { model.inspect == '#<Klass email: "alice@example.com", password: [FILTERED]>' }

    assert_pretty_inspect(model, <<~PRETTY_INSPECT)
      #{Kernel.instance_method(:to_s).bind_call(model).chop}
       email: "alice@example.com",
       password: [FILTERED]>
    PRETTY_INSPECT
  end

  test "The settings of `.filter_attributes` are valid for sublcass as well." do
    klass =
      Class.new(ActiveRecordCompose::Model) do
        def self.to_s = "Klass"

        attribute :email, :string
        attribute :password, :string

        self.filter_attributes += %i[password]
      end
    subclass =
      Class.new(klass) do
        def self.to_s = "Subclass"

        attribute :age, :integer
      end

    model = klass.new(email: "alice@example.com", password: "Secret")

    assert { model.inspect == '#<Klass email: "alice@example.com", password: [FILTERED]>' }

    assert_pretty_inspect(model, <<~PRETTY_INSPECT)
      #{Kernel.instance_method(:to_s).bind_call(model).chop}
       email: "alice@example.com",
       password: [FILTERED]>
    PRETTY_INSPECT

    model = subclass.new(email: "alice@example.com", password: "Secret", age: 25)

    assert { model.inspect == '#<Subclass email: "alice@example.com", password: [FILTERED], age: 25>' }

    assert_pretty_inspect(model, <<~PRETTY_INSPECT)
      #{Kernel.instance_method(:to_s).bind_call(model).chop}
       email: "alice@example.com",
       password: [FILTERED],
       age: 25>
    PRETTY_INSPECT
  end

  test "The `.filter_attributes` settings can be overwritten by sublcass." do
    klass =
      Class.new(ActiveRecordCompose::Model) do
        def self.to_s = "Klass"

        attribute :email, :string
        attribute :password, :string

        self.filter_attributes += %i[password]
      end
    subclass =
      Class.new(klass) do
        def self.to_s = "Subclass"

        attribute :age, :integer

        self.filter_attributes += %i[email]
      end

    model = klass.new(email: "alice@example.com", password: "Secret")

    assert { model.inspect == '#<Klass email: "alice@example.com", password: [FILTERED]>' }

    assert_pretty_inspect(model, <<~PRETTY_INSPECT)
      #{Kernel.instance_method(:to_s).bind_call(model).chop}
       email: "alice@example.com",
       password: [FILTERED]>
    PRETTY_INSPECT
    model = subclass.new(email: "alice@example.com", password: "Secret", age: 25)

    assert { model.inspect == "#<Subclass email: [FILTERED], password: [FILTERED], age: 25>" }

    assert_pretty_inspect(model, <<~PRETTY_INSPECT)
      #{Kernel.instance_method(:to_s).bind_call(model).chop}
       email: [FILTERED],
       password: [FILTERED],
       age: 25>
    PRETTY_INSPECT
  end

  test "The `.filter_attributes` setting can be overwritten to blanks using sublcass." do
    klass =
      Class.new(ActiveRecordCompose::Model) do
        def self.to_s = "Klass"

        attribute :email, :string
        attribute :password, :string

        self.filter_attributes += %i[password]
      end
    subclass =
      Class.new(klass) do
        def self.to_s = "Subclass"

        attribute :age, :integer

        self.filter_attributes = []
      end

    model = klass.new(email: "alice@example.com", password: "Secret")

    assert { model.inspect == '#<Klass email: "alice@example.com", password: [FILTERED]>' }

    assert_pretty_inspect(model, <<~PRETTY_INSPECT)
      #{Kernel.instance_method(:to_s).bind_call(model).chop}
       email: "alice@example.com",
       password: [FILTERED]>
    PRETTY_INSPECT

    model = subclass.new(email: "alice@example.com", password: "Secret", age: 25)

    assert { model.inspect == '#<Subclass email: "alice@example.com", password: "Secret", age: 25>' }

    assert_pretty_inspect(model, <<~PRETTY_INSPECT)
      #{Kernel.instance_method(:to_s).bind_call(model).chop}
       email: "alice@example.com",
       password: "Secret",
       age: 25>
    PRETTY_INSPECT

    subclass.filter_attributes = %i[age]

    assert { model.inspect == '#<Subclass email: "alice@example.com", password: "Secret", age: [FILTERED]>' }
  end

  test "displays `not available` for delegated attributes whose target is nil with allow_nil: false" do
    klass =
      Class.new(ActiveRecordCompose::Model) do
        def self.to_s = "Klass"

        def initialize(account = nil, profile = nil)
          @account = account
          @profile = profile
          super()
        end

        attribute :memo, :string, default: "hello"
        delegate_attribute :name, to: :account
        delegate_attribute :firstname, to: :profile, allow_nil: true

        private attr_reader :account, :profile
      end

    model = klass.new(nil, nil)

    assert { model.inspect == '#<Klass memo: "hello", name: not available, firstname: nil>' }

    assert_pretty_inspect(model, <<~PRETTY_INSPECT)
      #{Kernel.instance_method(:to_s).bind_call(model).chop}
       memo: "hello",
       name: not available,
       firstname: nil>
    PRETTY_INSPECT
  end

  test "returns `#<Klass>` without trailing space when model has no attributes" do
    klass =
      Class.new(ActiveRecordCompose::Model) do
        def self.to_s = "Klass"
      end

    model = klass.new

    assert { model.inspect == "#<Klass>" }
  end

  test "inspect and pretty_print guard against circular attribute references" do
    klass =
      Class.new(ActiveRecordCompose::Model) do
        def self.to_s = "Node"

        attribute :name, :string
        attribute :other
      end

    node = klass.new(name: "self")
    node.other = node

    assert { node.inspect == '#<Node name: "self", other: #<Node ...>>' }
    assert_pretty_inspect(node, <<~PRETTY_INSPECT)
      #{Kernel.instance_method(:to_s).bind_call(node).chop}
       name: "self",
       other: #<Node ...>>
    PRETTY_INSPECT

    a = klass.new(name: "a")
    b = klass.new(name: "b", other: a)
    a.other = b

    assert { a.inspect == '#<Node name: "a", other: #<Node name: "b", other: #<Node ...>>>' }
  end

  test "inspect works on a frozen model even when a delegated attribute target is nil" do
    klass =
      Class.new(ActiveRecordCompose::Model) do
        def self.to_s = "Klass"

        def initialize(account = nil)
          @account = account
          super()
        end

        attribute :memo, :string, default: "hello"
        delegate_attribute :name, to: :account

        private attr_reader :account
      end

    model = klass.new(nil).freeze

    assert { model.inspect == '#<Klass memo: "hello", name: not available>' }
  end

  test "inspect does not swallow Module::DelegationError raised by an attribute value's #inspect" do
    klass =
      Class.new(ActiveRecordCompose::Model) do
        def self.to_s = "Klass"

        attribute :obj
      end

    bad_obj = Object.new
    def bad_obj.inspect
      raise Module::DelegationError, "error inside value#inspect"
    end

    model = klass.new(obj: bad_obj)

    e = assert_raises(Module::DelegationError) { model.inspect }
    if Gem::Version.new(RUBY_VERSION) >= Gem::Version.new("3.2")
      assert { e.message == "error inside value#inspect" }
    else
      assert { e.message.start_with?("error inside value#inspect") }
    end
  end

  test "displays `not available` for delegated attributes unloaded via select" do
    klass =
      Class.new(ActiveRecordCompose::Model) do
        def self.to_s = "Klass"

        def initialize(account)
          @account = account
          super()
          models << account
        end

        delegate_attribute :name, :email, to: :account

        private attr_reader :account
      end

    created = Account.create!(name: "alice", email: "alice@example.com")
    partial = Account.select(:id, :email).find(created.id)
    model = klass.new(partial)

    assert { model.inspect == '#<Klass name: not available, email: "alice@example.com">' }

    assert_pretty_inspect(model, <<~PRETTY_INSPECT)
      #{Kernel.instance_method(:to_s).bind_call(model).chop}
       name: not available,
       email: "alice@example.com">
    PRETTY_INSPECT
  end

  test "inspect does not swallow ActiveModel::MissingAttributeError raised by an attribute value's #inspect" do
    klass =
      Class.new(ActiveRecordCompose::Model) do
        def self.to_s = "Klass"

        attribute :obj
      end

    bad_obj = Object.new
    def bad_obj.inspect
      raise ActiveModel::MissingAttributeError, "error inside value#inspect"
    end

    model = klass.new(obj: bad_obj)

    e = assert_raises(ActiveModel::MissingAttributeError) { model.inspect }
    if Gem::Version.new(RUBY_VERSION) >= Gem::Version.new("3.2")
      assert { e.message == "error inside value#inspect" }
    else
      assert { e.message.start_with?("error inside value#inspect") }
    end
  end

  private

  def assert_pretty_inspect(object, expected)
    out = StringIO.new
    PP.pp(object, out)
    actual = out.string

    assert_equal expected, actual
  end
end
