# ActiveRecordCompose

ActiveRecordCompose lets you build form objects that combine multiple ActiveRecord models into a single, unified interface.
More than a simple form object, ActiveRecordCompose is designed as a **business-oriented composed model** that encapsulates complex operations, such as user registration spanning multiple tables, making them easier to write, validate, and maintain.

[![Gem Version](https://badge.fury.io/rb/active_record_compose.svg)](https://badge.fury.io/rb/active_record_compose)
![CI](https://github.com/hamajyotan/active_record_compose/workflows/CI/badge.svg)
[![Ask DeepWiki](https://deepwiki.com/badge.svg)](https://deepwiki.com/hamajyotan/active_record_compose)

## Table of Contents

- [Motivation](#motivation)
- [Installation](#installation)
- [Quick Start](#quick-start)
  - [Basic Example](#basic-example)
  - [Attribute Delegation](#attribute-delegation)
  - [Unified Error Handling](#unified-error-handling)
  - [I18n Support](#i18n-support)
- [Advanced Usage](#advanced-usage)
  - [Destroy Option](#destroy-option)
  - [Callback ordering with `#persisted?`](#callback-ordering-with-persisted)
  - [Notes on adding models dynamically](#notes-on-adding-models-dynamically)
  - [Notes on initialization order](#notes-on-initialization-order)
  - [Notes on calling `#save` inside an existing transaction](#notes-on-calling-save-inside-an-existing-transaction)
- [Sample Application](#sample-application)
- [Links](#links)
- [Development](#development)
- [Contributing](#contributing)
- [License](#license)
- [Code of Conduct](#code-of-conduct)

## Motivation

In Rails, `ActiveRecord::Base` is responsible for persisting data to the database and modeling application behavior through validations and callbacks.

However, when a single model must serve multiple different use cases, you often end up with conditional validations (`on: :context`) or workarounds like `save(validate: false)`.
This mixes unrelated concerns into one model, leading to unnecessary complexity.

`ActiveModel::Model` helps address this by providing a familiar API (`attribute`, `errors`, validations, callbacks) without persistence, allowing you to isolate logic per use case.

**ActiveRecordCompose** builds on `ActiveModel::Model` and provides a powerful **business object** that acts as a first-class model within Rails.
- Transparently accesses attributes across multiple models
- Saves all associated models atomically in a transaction
- Collects and exposes error information consistently

This leads to cleaner domain models, better separation of concerns, and fewer surprises in validations and callbacks.

## Installation

To install `active_record_compose`, just put this line in your Gemfile:

```ruby
gem 'active_record_compose'
```

Then bundle

```sh
$ bundle
```

## Quick Start

For a complete runnable application, see the Sample Application section below.

The examples in this section focus on ActiveRecordCompose itself and intentionally omit surrounding application code such as migrations, routes, views, and jobs.

### Basic Example

Suppose you have two models:

```ruby
class Account < ApplicationRecord
  has_one :profile
  validates :name, :email, presence: true
end

class Profile < ApplicationRecord
  belongs_to :account
  validates :firstname, :lastname, :age, presence: true
end
```

You can compose them into one form object:

```ruby
class UserRegistration < ActiveRecordCompose::Model
  def initialize(attributes = {})
    @account = Account.new
    @profile = @account.build_profile
    super(attributes)
    models << account << profile
  end

  attribute :terms_of_service, :boolean
  validates :terms_of_service, presence: true
  validates :email, confirmation: true

  after_commit :send_email_message

  delegate_attribute :name, :email, to: :account
  delegate_attribute :firstname, :lastname, :age, to: :profile

  private

  attr_reader :account, :profile

  def send_email_message
    SendEmailConfirmationJob.perform_later(account)
  end
end
```

Example usage:

```ruby
# === Standalone script ===
registration = UserRegistration.new
registration.update!(
  name: "foo",
  email: "bar@example.com",
  firstname: "taro",
  lastname: "yamada",
  age: 18,
  email_confirmation: "bar@example.com",
  terms_of_service: true,
)
# `#update!` SQL log
#   BEGIN immediate TRANSACTION
#   INSERT INTO "accounts" ("created_at", "email", "name", "updated_at") VALUES (...
#   INSERT INTO "profiles" ("account_id", "age", "created_at", "firstname", "lastname", ...
#   COMMIT TRANSACTION


# === Or, in a Rails controller with strong parameters ===
class UserRegistrationsController < ApplicationController
  def create
    @registration = UserRegistration.new(user_registration_params)
    if @registration.save
      redirect_to root_path, notice: "Registered!"
    else
      render :new
    end
  end

  private
  def user_registration_params
    params.require(:user_registration).permit(
      :name, :email, :firstname, :lastname, :age, :email_confirmation, :terms_of_service
    )
  end
end
```

Both `Account` and `Profile` will be updated **atomically in one transaction**.

### Attribute Delegation

`delegate_attribute` allows transparent access to attributes of inner models:

```ruby
delegate_attribute :name, :email, to: :account
delegate_attribute :firstname, :lastname, :age, to: :profile
```

They are also included in `#attributes`:

```ruby
registration.attributes
# => {
#   "terms_of_service" => true,
#   "email" => nil,
#   "name" => "foo",
#   "age" => nil,
#   "firstname" => nil,
#   "lastname" => nil
# }
```

When using `delegate_attribute`, initialize delegation targets before calling `super` in `#initialize`.
See [Notes on initialization order](#notes-on-initialization-order) for details.

### Unified Error Handling

Validation errors from the inner models are collected into the composed object:

```ruby
user_registration = UserRegistration.new(
  email: "foo@example.com",
  email_confirmation: "BAZ@example.com",
  age: 18,
  terms_of_service: true,
)

user_registration.save # => false

user_registration.errors.full_messages
# => [
#   "Name can't be blank",
#   "Firstname can't be blank",
#   "Lastname can't be blank",
#   "Email confirmation doesn't match Email"
# ]
```

### I18n Support

When `#save!` raises `ActiveRecord::RecordInvalid`,
make sure you have locale entries such as:

```yaml
en:
  activemodel:
    errors:
      messages:
        record_invalid: 'Validation failed: %{errors}'
```

For more complete usage patterns, see the [Sample Application](#sample-application) below.

## Advanced Usage

### Destroy Option

```ruby
models.push(profile, destroy: true)
```

This deletes the model on `#save` instead of persisting it.
Conditional deletion is also supported:

```ruby
models.push(profile, destroy: -> { profile_field_is_blank? })
```

### Callback ordering with `#persisted?`

The result of `#persisted?` determines **which callbacks are fired**:

- `persisted? == false` -> create callbacks (`before_create`, `after_create`, ...)
- `persisted? == true` -> update callbacks (`before_update`, `after_update`, ...)

This matches the behavior of normal ActiveRecord models.

```ruby
class ComposedModel < ActiveRecordCompose::Model
  before_save     { puts "before_save" }
  before_create   { puts "before_create" }
  before_update   { puts "before_update" }
  after_create    { puts "after_create" }
  after_update    { puts "after_update" }
  after_save      { puts "after_save" }

  def persisted?
    account.persisted?
  end
end
```

Example:

```ruby
# When persisted? == false
model = ComposedModel.new

model.save
# => before_save
# => before_create
# => after_create
# => after_save

# When persisted? == true
model = ComposedModel.new
def model.persisted?; true; end

model.save
# => before_save
# => before_update
# => after_update
# => after_save
```

### Notes on adding models dynamically

Avoid adding models to the `models` array **after validation has already run**
(for example, inside `after_validation` or `before_save` callbacks).

```ruby
class Example < ActiveRecordCompose::Model
  before_save { models << AnotherModel.new }
end
```

In this case, the newly added model will **not** run validations for the current save cycle.
This may look like a bug, but it is the expected behavior: validations are only applied
to models that were registered before validation started.

We intentionally do not restrict this at the framework level, since there may be valid
advanced use cases where models are manipulated dynamically.
Instead, this behavior is documented here so that developers can make an informed decision.

### Notes on initialization order

When using `delegate_attribute`, initialize delegation targets (e.g., `@account = ...`)
**before** calling `super` in `#initialize`:

```ruby
class Example < ActiveRecordCompose::Model
  def initialize(account, attributes = {})
    @account = account
    super(attributes)
    models << account
  end

  delegate_attribute :name, to: :account

  private

  attr_reader :account
end
```

`super(attributes)` passes `attributes` to `assign_attributes`, which immediately writes
to delegated attributes. If `super(attributes)` is called while the delegation target is
still `nil`, writing to a delegated attribute will raise `ActiveSupport::DelegationError`
(or silently be ignored when `allow_nil: true`).

Calling `super()` without delegated attributes before assigning delegation targets does not
evaluate the targets during `super()`, so existing code written that way continues to work.
However, initializing delegation targets before `super` is recommended to avoid subtle
errors when `attributes` are later passed to `super`.

### Notes on calling `#save` inside an existing transaction

ActiveRecordCompose intentionally follows the transaction semantics of `ActiveRecord::Base#save`:
internally, `#save` wraps inner model saves in `connection.transaction` without `requires_new: true`
to stay consistent with ActiveRecord and avoid implicit `SAVEPOINT` overhead on every nested call.

Because of this, when `#save` is called inside an already open outer transaction and fails partway
through (for example, when a second inner model's `before_save` throws `:abort`), the internal
`ActiveRecord::Rollback` does not roll back earlier inner models if the outer transaction commits.

If atomicity within an outer transaction is required, either use `#save!` (so the raised exception
rolls back the outer transaction) or explicitly roll back a savepoint block:

```ruby
# Option 1: roll back the entire outer transaction on failure
ApplicationRecord.transaction do
  model.save!
end

# Option 2: roll back only the model's changes via a savepoint while continuing the outer transaction
ApplicationRecord.transaction do
  ApplicationRecord.transaction(requires_new: true) do
    raise ActiveRecord::Rollback unless model.save
  end
end
```

Note that simply wrapping `model.save` in `transaction(requires_new: true)` without raising
`ActiveRecord::Rollback` is not enough, because `#save` returns `false` normally and causes
the savepoint to be released.

## Sample Application

The sample app demonstrates a more complete usage of ActiveRecordCompose
(e.g., user registration flows involving multiple models).
It is not meant to cover every possible pattern, but can serve as a reference
for putting the library into practice.

Try it out in your browser with GitHub Codespaces (or locally):

- https://github.com/hamajyotan/active_record_compose-example

## Links

- [API Documentation (YARD)](https://hamajyotan.github.io/active_record_compose/)
- [Blog article introducing the concept](https://dev.to/hamajyotan/smart-way-to-update-multiple-models-simultaneously-in-rails-51b6)

## Development

After checking out the repo, run `bin/setup` to install dependencies. Then, run `rake spec` to run the tests. You can also run `bin/console` for an interactive prompt that will allow you to experiment.

To install this gem onto your local machine, run `bundle exec rake install`. To release a new version, update the version number in `version.rb`, and then run `bundle exec rake release`, which will create a git tag for the version, push git commits and the created tag, and push the `.gem` file to [rubygems.org](https://rubygems.org).

## Contributing

Bug reports and pull requests are welcome on GitHub at https://github.com/hamajyotan/active_record_compose. This project is intended to be a safe, welcoming space for collaboration, and contributors are expected to adhere to the [code of conduct](https://github.com/hamajyotan/active_record_compose/blob/main/CODE_OF_CONDUCT.md).

## License

The gem is available as open source under the terms of the [MIT License](https://opensource.org/licenses/MIT).

## Code of Conduct

Everyone interacting in the ActiveRecordCompose project's codebases, issue trackers, chat rooms and mailing lists is expected to follow the [code of conduct](https://github.com/hamajyotan/active_record_compose/blob/main/CODE_OF_CONDUCT.md).

