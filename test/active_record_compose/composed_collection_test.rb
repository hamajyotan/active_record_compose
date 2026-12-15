# frozen_string_literal: true

require "test_helper"

class ActiveRecordCompose::ComposedCollectionTest < ActiveSupport::TestCase
  test "#empty should return true if the element is absent and false if the element is present" do
    collection = ActiveRecordCompose::ComposedCollection.new(nil)

    assert { collection.empty? }

    collection << Account.new

    refute { collection.empty? }
  end

  test "can be made empty by #clear" do
    collection = ActiveRecordCompose::ComposedCollection.new(nil)
    collection << Account.new
    collection.clear

    assert { collection.empty? }
  end

  test "#delete to exclude specific elements" do
    collection = ActiveRecordCompose::ComposedCollection.new(nil)
    account = Account.new
    profile = Profile.new
    collection << account << profile

    assert { collection.first == account }

    collection.delete(account)

    assert { collection.first == profile }
  end

  test "#delete will delete the specified model regardless of the options used when adding it" do
    collection = ActiveRecordCompose::ComposedCollection.new(nil)
    account = Account.new
    profile = Profile.new
    collection.push(account, destroy: false)
    collection.push(profile)
    collection.push(account, destroy: true)

    assert { collection.first == account }
    assert { collection.count == 3 }

    collection.delete(account)

    assert { collection.first == profile }
    assert { collection.count == 1 }
  end

  test "#delete and deduplication keep working after an ActiveRecord model is saved and its hash changes" do
    collection = ActiveRecordCompose::ComposedCollection.new(nil)
    account = Account.new(name: "Alice", email: "alice@example.com")
    collection << account

    account.save!

    collection << account
    assert { collection.count == 1 }

    assert { collection.delete(account) == collection }
    assert { collection.empty? }
  end

  test "nil models are filtered out before evaluating :if or :destroy procs" do
    klass = Class.new(ActiveRecordCompose::Model) do
      def initialize(account)
        super()
        models << account
        models.push(nil, if: ->(m) { m.persisted? }, destroy: ->(m) { m.persisted? })
      end
    end

    account = Account.new(name: "Alice", email: "alice@example.com")
    model = klass.new(account)

    assert { model.save! }
    assert { account.persisted? }
  end

  test "push raises ArgumentError when :if option is not a Symbol, Proc, or nil" do
    collection = ActiveRecordCompose::ComposedCollection.new(Object.new)
    account = Account.new(name: "Alice", email: "alice@example.com")

    assert_raises(ArgumentError) { collection.push(account, if: false) }
    assert_raises(ArgumentError) { collection.push(account, if: true) }
    assert_raises(ArgumentError) { collection.push(account, if: "method_name") }
  end
end
