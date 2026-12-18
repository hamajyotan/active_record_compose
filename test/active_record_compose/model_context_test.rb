# frozen_string_literal: true

require "test_helper"

class ActiveRecordCompose::ModelContextTest < ActiveSupport::TestCase
  class ComposedModel < ActiveRecordCompose::Model
    def initialize(attributes)
      @account = Account.new
      @profile = account.then { _1.profile || _1.build_profile }
      super
      models << account << profile
    end

    attribute :accept, :boolean, default: true
    validates :accept, presence: true, on: :education

    delegate_attribute :name, :email, to: :account
    delegate_attribute :firstname, :lastname, :age, to: :profile

    private

    attr_reader :account, :profile
  end

  test "#valid without `:context` Validations with `:on` do not work." do
    assert { new_model.valid? }
    assert { new_model(accept: false).valid? }
  end

  test "if `context` is specified, then the `:on` validation on the model will work on #valid? operation." do
    assert { new_model.valid?(:education) }

    model = new_model(accept: false)
    assert { model.invalid?(:education) }
    assert { model.errors.of_kind?(:accept, :blank) }
    assert { model.errors.to_a == [ "Accept can't be blank" ] }
  end

  test "if `context` is specified, then the `:on` validation on inner models will work on #valid? operation." do
    assert { new_model.valid?(:education) }

    model = new_model(email: "foo@example.com", age: 99)
    assert { model.invalid?(:education) }
    assert { model.errors.of_kind?(:email, :invalid) }
    assert { model.errors.of_kind?(:age, :less_than_or_equal_to) }
    expected_error_messasges =
      [
        "Age must be less than or equal to 18",
        "Email is invalid"
      ]
    assert { model.errors.to_a.sort == expected_error_messasges.sort }
  end

  test "if `context` is specified, then the `:on` validation on inner models will work on #validate operation." do
    assert { new_model.validate(:education) }

    model = new_model(email: "foo@example.com", age: 99)
    refute { model.validate(:education) }
    assert { model.errors.of_kind?(:email, :invalid) }
    assert { model.errors.of_kind?(:age, :less_than_or_equal_to) }
    expected_error_messages =
      [
        "Age must be less than or equal to 18",
        "Email is invalid"
      ]
    assert { model.errors.to_a.sort == expected_error_messages.sort }
  end

  test "#validate dispatches dynamically when a subclass overrides #valid?" do
    subclass = Class.new(ComposedModel) do
      attr_reader :valid_called

      def valid?(context = nil)
        @valid_called = true
        super
      end
    end

    model = subclass.new(valid_attributes)
    assert { model.validate(:education) }
    assert { model.valid_called }
  end

  test "#save without the `:context` option does not affect the `:on` specified validation." do
    assert_difference -> { Account.count } => 1, -> { Profile.count } => 1 do
      assert { new_model.save }
    end
    assert_difference -> { Account.count } => 1, -> { Profile.count } => 1 do
      new_model(accept: false).save
    end
  end

  test "#save with `:context` option means that the validation with `:on` on the model works." do
    assert_difference -> { Account.count } => 1, -> { Profile.count } => 1 do
      assert { new_model.save(context: :education) }
    end

    assert_no_changes -> { Account.count }, -> { Profile.count } do
      model = new_model(accept: false)

      refute { model.save(context: :education) }
      assert { model.errors.of_kind?(:accept, :blank) }
      assert { model.errors.to_a == [ "Accept can't be blank" ] }
    end
  end

  test "#save with `:context` option means that the validation with `:on` on the inner models works." do
    assert_difference -> { Account.count } => 1, -> { Profile.count } => 1 do
      assert { new_model.save(context: :education) }
    end

    assert_no_changes -> { Account.count }, -> { Profile.count } do
      model = new_model(email: "foo@example.com", age: 99)

      refute { model.save(context: :education) }
      assert { model.errors.of_kind?(:email, :invalid) }
      assert { model.errors.of_kind?(:age, :less_than_or_equal_to) }
      assert { model.errors.to_a.sort == [ "Age must be less than or equal to 18", "Email is invalid" ].sort }
    end
  end

  test "on: :create and on: :update validations on the composed model run according to #persisted?" do
    klass = Class.new(ActiveRecordCompose::Model) do
      attribute :create_code, :string
      attribute :update_code, :string
      attribute :is_persisted, :boolean, default: false

      validates :create_code, presence: true, on: :create
      validates :update_code, presence: true, on: :update

      def persisted? = is_persisted
    end

    new_record = klass.new(is_persisted: false)
    assert { new_record.invalid? }
    assert { new_record.errors.of_kind?(:create_code, :blank) }
    refute { new_record.errors.of_kind?(:update_code, :blank) }

    persisted_record = klass.new(is_persisted: true)
    assert { persisted_record.invalid? }
    refute { persisted_record.errors.of_kind?(:create_code, :blank) }
    assert { persisted_record.errors.of_kind?(:update_code, :blank) }
  end

  test "default :update context on a persisted composed model does not override :create context of a new inner model" do
    inner_class = Class.new(Account) do
      self.table_name = "accounts"
      validates :name, format: { with: /\Anew_/ }, on: :create
    end

    outer_class = Class.new(ActiveRecordCompose::Model) do
      def initialize(inner)
        super()
        models << inner
      end

      def persisted? = true
    end

    inner = inner_class.new(name: "invalid", email: "alice@example.com")
    outer = outer_class.new(inner)

    assert { outer.invalid? }
    assert { outer.errors.of_kind?(:name, :invalid) }
  end

  private

  def new_model(attributes = {}) = ComposedModel.new(valid_attributes.merge(attributes))

  def valid_attributes
    {
      accept: true,
      name: "foo",
      email: "foo@example.edu",
      firstname: "bar",
      lastname: "baz",
      age: 12
    }
  end
end
