## [Unreleased]

* Wrap `#update` and `#update!` in a transaction to cover `assign_attributes` side-effects.
  ([#111](https://github.com/hamajyotan/active_record_compose/pull/111))
* Raise `ActiveRecord::RecordNotSaved` from `#save!` and `#update!` when a callback raises `ActiveRecord::Rollback`.
  ([#131](https://github.com/hamajyotan/active_record_compose/pull/131))
  - Prevents `#save!` and `#update!` from silently returning `false` on rollback and ensures enclosing outer transactions are rolled back.
* Improve transaction callback (`before_commit` / `after_commit` / `after_rollback`) handling across multi-DB, savepoints, outer transactions, and re-entrant saves.
  ([#123](https://github.com/hamajyotan/active_record_compose/pull/123),
  [#113](https://github.com/hamajyotan/active_record_compose/pull/113),
  [#109](https://github.com/hamajyotan/active_record_compose/pull/109),
  [#115](https://github.com/hamajyotan/active_record_compose/pull/115),
  [#126](https://github.com/hamajyotan/active_record_compose/pull/126),
  [#112](https://github.com/hamajyotan/active_record_compose/pull/112),
  [#116](https://github.com/hamajyotan/active_record_compose/pull/116),
  [#132](https://github.com/hamajyotan/active_record_compose/pull/132),
  [#133](https://github.com/hamajyotan/active_record_compose/pull/133),
  [#137](https://github.com/hamajyotan/active_record_compose/pull/137),
  [#139](https://github.com/hamajyotan/active_record_compose/pull/139))
  - Fixes partial multi-DB rollbacks, outer/savepoint rollbacks, aborted saves before persistence, sibling savepoint rollbacks, premature `before_commit`, re-entrant `#save` calls, callback error recovery, nested `joinable: false` transactions, failed saves inside committed outer transactions, and invalidated transaction state detection on Rails 7.1.
* Fix connection pool resolution in `TransactionSupport#connection_pools`.
  ([#124](https://github.com/hamajyotan/active_record_compose/pull/124),
  [#117](https://github.com/hamajyotan/active_record_compose/pull/117))
  - Uses `.connection_pool` directly (fixing `NoMethodError` on Rails 7.1 when no pool is established) and only falls back to the default pool at root.
* Fix `#valid?` and `#validate` edge cases.
  ([#128](https://github.com/hamajyotan/active_record_compose/pull/128),
  [#127](https://github.com/hamajyotan/active_record_compose/pull/127),
  [#106](https://github.com/hamajyotan/active_record_compose/pull/106),
  [#121](https://github.com/hamajyotan/active_record_compose/pull/121))
  - Returns `false` when errors are added in `after_validation` or when an inner model aborts validation without errors, delegates `#validate` to `#valid?`, and supports `#valid?` on frozen models.
* Allow freezing models before `#save` or inside validation, save, and transaction callbacks without raising `FrozenError`.
  ([#130](https://github.com/hamajyotan/active_record_compose/pull/130))
* Preserve delegated attribute inheritance when `define_attribute_methods` or `define_attribute_method` is called on a subclass.
  ([#114](https://github.com/hamajyotan/active_record_compose/pull/114))
* Fix `.attribute` overriding `.delegate_attribute` with `private` delegated methods, `alias_attribute` names, subclass overrides, or invalid attribute options.
  ([#138](https://github.com/hamajyotan/active_record_compose/pull/138),
  [#140](https://github.com/hamajyotan/active_record_compose/pull/140))
* Fix attribute predicate methods (`?`) raising `ArgumentError` when an attribute is named `:query`.
  ([#134](https://github.com/hamajyotan/active_record_compose/pull/134))
* Respect `prepend: true` and avoid mutating caller options hash in `TransactionSupport` callback registration.
  ([#103](https://github.com/hamajyotan/active_record_compose/pull/103),
  [#118](https://github.com/hamajyotan/active_record_compose/pull/118))
* Validate arguments in `.delegate_attribute` and `ComposedCollection#push`, and guard uninitialized `#attribute=`.
  ([#120](https://github.com/hamajyotan/active_record_compose/pull/120),
  [#125](https://github.com/hamajyotan/active_record_compose/pull/125),
  [#105](https://github.com/hamajyotan/active_record_compose/pull/105),
  [#108](https://github.com/hamajyotan/active_record_compose/pull/108))
* Sync `Rails.application.config.filter_parameters` into `ActiveRecordCompose::Model.filter_attributes` during Rails initialization even before `ActiveRecord::Base` is loaded.
  ([#135](https://github.com/hamajyotan/active_record_compose/pull/135))
* Improve `#inspect` and `#pretty_print` safety against circular references, nested `Module::DelegationError`, and `ActiveModel::MissingAttributeError`.
  ([#110](https://github.com/hamajyotan/active_record_compose/pull/110),
  [#122](https://github.com/hamajyotan/active_record_compose/pull/122),
  [#129](https://github.com/hamajyotan/active_record_compose/pull/129))
* doc: Clarify YARD documentation for `#save`, `ComposedCollection#push`, and `TransactionSupport#connection_pools`.
  ([#104](https://github.com/hamajyotan/active_record_compose/pull/104),
  [#107](https://github.com/hamajyotan/active_record_compose/pull/107),
  [#119](https://github.com/hamajyotan/active_record_compose/pull/119))

## [1.4.2] - 2026-12-14

* Deprecate `#dup` and `#clone` on `ActiveRecordCompose::Model`.
  ([#102](https://github.com/hamajyotan/active_record_compose/pull/102))
  - Calling `#dup` or `#clone` now emits a deprecation warning via `ActiveRecordCompose.deprecator` and will raise `TypeError` in 1.5.0.
* Use Rails 7.2+ `Transaction` callback API (`before_commit` / `after_commit` / `after_rollback`) instead of `add_transaction_record`.
  ([#93](https://github.com/hamajyotan/active_record_compose/pull/93))
  - Reduces reliance on ActiveRecord's private `add_transaction_record` API on Rails 7.2+ while preserving compatibility with Rails 7.1.
* Generate attribute methods directly for delegated attributes.
  ([#90](https://github.com/hamajyotan/active_record_compose/pull/90))
  - Delegated attributes now integrate directly with `ActiveModel::AttributeMethods` (such as `#foo?` and custom
    attribute method affixes) instead of relying on `method_missing`.
* Use `object_id` for `WrappedModel` equality and hashing in `ComposedCollection`.
  ([#92](https://github.com/hamajyotan/active_record_compose/pull/92))
  - Prevents distinct model instances with the same `==` / `hash` (or whose `hash` changes on save) from colliding in `#models`.
* Keep delegated attributes ordered after plain attributes when overriding.
  ([#85](https://github.com/hamajyotan/active_record_compose/pull/85))
  - When a plain attribute declared with `.attribute` is overridden by `.delegate_attribute`, `.attribute_names`,
    `#attribute_names`, and `#attributes` now consistently place delegated attributes after plain attributes.
* Fix `before_commit` and `after_commit` callbacks with savepoint (`requires_new: true`) transactions.
  ([#97](https://github.com/hamajyotan/active_record_compose/pull/97))
* Avoid registering commit callbacks on an outer transaction when `#save` fails.
  ([#98](https://github.com/hamajyotan/active_record_compose/pull/98))
* Detect circular references in `TransactionSupport#connection_pools`.
  ([#95](https://github.com/hamajyotan/active_record_compose/pull/95))
  - Raises `ActiveRecordCompose::CircularReferenceDetected` instead of `SystemStackError` when saving circularly nested models.
* Filter `nil` models before evaluating `:if` and `:destroy` options in `ComposedCollection`.
  ([#94](https://github.com/hamajyotan/active_record_compose/pull/94))
* Avoid evaluating overridden plain attributes in `#attributes`.
  ([#96](https://github.com/hamajyotan/active_record_compose/pull/96))
* Display `not available` in `#inspect` and `#pretty_print` when a delegated attribute raises `Module::DelegationError`.
  ([#86](https://github.com/hamajyotan/active_record_compose/pull/86))
  - Calling `#inspect` or `#pretty_print` when a delegation target is `nil` (without `allow_nil: true`)
    no longer raises `Module::DelegationError` and instead renders `not available` for that attribute.
* Omit trailing space in `#inspect` when a model has no attributes.
  ([#91](https://github.com/hamajyotan/active_record_compose/pull/91))
* doc: Document delegation target initialization order and outer transaction atomicity behavior for `#save`.
  ([#89](https://github.com/hamajyotan/active_record_compose/pull/89),
  [#101](https://github.com/hamajyotan/active_record_compose/pull/101))

## [1.4.1] - 2026-11-23

* Fix attribute methods resolved via `method_missing` reading all delegated attributes.
  ([#80](https://github.com/hamajyotan/active_record_compose/pull/80))
  - When generated attribute methods are removed (e.g. by calling `attribute_method_suffix` after declaring attributes),
    attribute methods such as `#foo`, `#foo?` were resolved by building the whole `#attributes` hash.
  - As a result, they raised `ActiveSupport::DelegationError` when the delegation target of an unrelated attribute was nil.
  - Attribute methods are now determined by attribute name only, without reading any attribute values.
* Reset `@transaction_coordinator` on `#dup`.
  ([#83](https://github.com/hamajyotan/active_record_compose/pull/83))
  - Duplicating a model inside a transaction no longer shares `@transaction_coordinator` with the original instance.
* Fix overriding and redeclaring attributes with `delegate_attribute`.
  ([#84](https://github.com/hamajyotan/active_record_compose/pull/84))
  - Remove conflicting `delegated_attributes` entries and delegation methods when `.attribute` is declared with the same name, and deduplicate `attribute_names`.
* refactor: Refactor `define_delegated_attribute` and optimize `#attributes` merging.
  ([#81](https://github.com/hamajyotan/active_record_compose/pull/81),
  [#82](https://github.com/hamajyotan/active_record_compose/pull/82))

## [1.4.0] - 2026-10-14

* Use a dedicated deprecator for deprecated APIs.
  ([#75](https://github.com/hamajyotan/active_record_compose/pull/75))
* Fix `before_commit` callback timing for transactions spanning multiple database connections.
  ([#76](https://github.com/hamajyotan/active_record_compose/pull/76))
  - Ensure that `before_commit` callbacks are invoked at the appropriate point before the outermost transaction commits.
  - Leave behavior unchanged when all models use a single database connection.
* Perform validations outside a transaction.
  ([#78](https://github.com/hamajyotan/active_record_compose/pull/78))
* Execute inner models' `after_commit` callbacks before outer models' callbacks.
  ([#79](https://github.com/hamajyotan/active_record_compose/pull/79))
* Add `ActiveRecordCompose::UninitializedAttribute#record`.

## [1.3.0] - 2026-08-09

* Support secondary and multiple database
  ([#74](https://github.com/hamajyotan/active_record_compose/pull/74))
  - When models connecting to different databases are used together, the system behaves in a manner simulating a two-phase commit.
  - Due to the nature of the ActiveRecord API supported by Rails, a true two-phase commit is not implemented; instead, transactions are nested when multiple database connections are involved.
  - Note that operations remain unchanged when all models belong to a single primary database.

## [1.2.1] - 2026-03-21

* Improved clarity of error when accessing uninitialized attributes.
  ([#71](https://github.com/hamajyotan/active_record_compose/pull/71))
* doc: Minor document adjustments, etc.

## [1.2.0] - 2026-01-05

* Avoid issuing multiple saves on the same object.
  ([#56](https://github.com/hamajyotan/active_record_compose/pull/56))
* The storage of `#models` has been changed from an Array to a Set.
  This prevents duplicate additions of the same object and option combinations.
  Also, `#models#delete` now deletes the model regardless of the options used when it was added.
  ([#57](https://github.com/hamajyotan/active_record_compose/pull/57))
* Adding an `ActiveRecordCompose::Model` to `#models` now throws an error if there is a circular reference.
  ([#58](https://github.com/hamajyotan/active_record_compose/pull/58))

## [1.1.1] - 2025-12-04

* fix: the save method would return nil instead of false.
* doc: We've simplified the documentation comment yard.

## [1.1.0] - 2025-11-19

* Implemented ActiveRecord-like #inspect
  In activerecord's `#inspect`, the string is a list of attributes, and we have reproduced a similar format.
  ([#45](https://github.com/hamajyotan/active_record_compose/pull/45))
* `.with_connection` `.lease_connection` and `.connection` are deprecated. Use `ActiveRecord::Base.with_connection` etc. instead.
  ([#46](https://github.com/hamajyotan/active_record_compose/pull/46))
* refactor: Remove `ActiveRecord::Transactions` module dependency
  ([#44](https://github.com/hamajyotan/active_record_compose/pull/44))

## [1.0.1] - 2025-10-17

* Removed the private interface `composite_primary_key?`
  This was previously an internal ActiveRecord dependency, but was not exposed in the release version.
  ([#39](https://github.com/hamajyotan/active_record_compose/pull/39))
* Relaxed ActiveRecord dependency upper bound to < 8.2
  ([#42](https://github.com/hamajyotan/active_record_compose/pull/42))

## [1.0.0] - 2025-09-23

- drop support rails 7.0.x

## [0.12.0] - 2025-08-21

- Omits default arguments for `#update` and `#update!`. It's to align I/F with ActiveRecord.
  ([#25](https://github.com/hamajyotan/active_record_compose/pull/25))
  - `#update(attributes = {})` to `#update(attributes)`
  - `#update!(attributes = {})` to `#update!(attributes)`
- Omitted Specify instance variables in the `:to` option of `delegate_attribute`.
  ([#29](https://github.com/hamajyotan/active_record_compose/pull/29))
- Omitted `#destroy` and `#touch` from `ActiveRecordCompose::Model`.
  These were unintentionally provided by the `ActiveRecord::Transactions` module. The but in fact did not work correctly.
  ([#27](https://github.com/hamajyotan/active_record_compose/pull/27))

## [0.11.3] - 2025-07-13

- refactor: Aggregation attribute module.
  ([#24](https://github.com/hamajyotan/active_record_compose/pull/24))
- Warn against specifying instance variables, etc. directly in the `:to` option of `delegate_attribute`.
  - Deprecated:
    ```ruby
    delegate_attribute :foo, to: :@model
    ```
  - Recommended:
    ```ruby
    delegate_attribute :foo, to: :model
    private
    attr_reader :model
    ```
- doc: Expansion of yard documentation comments.

## [0.11.2] - 2025-06-29

- `ActiveModel::Attributes.attribute_names` now takes into account attributes declared in `.delegate_attribute`
- relax rubocop config.
- refactor: extract persistence module
- Add upper version.
- refactor: extract Delegation class

## [0.11.1] - 2025-06-10

- fix: Because `define_attribute_methods` was not executed, `#attributes` was evaluated each time `attribute?` was called.

## [0.11.0] - 2025-05-30

- `#attribute_names` now takes into account attributes declared in `.delegate_attribute`
- Implemented query methods with a `?` suffix for each attribute.
  Their evaluation behavior is consistent with ActiveRecord.
  For example:
  - Defining `attribute :foo` allows calling `model.foo?`.
  - Defining `delegate_attribute :bar, to: :other` allows calling `model.bar?`.

## [0.10.0] - 2025-04-07

- avoid twice validation. As a side effect, save must accept argument `#save(**options)`.
  In line with this, the model to be put into models must be
  at least responsive to `model.valid? && model.save(validate: false)`, not `model.save()` (no arguments).
- supports context as the first argument of `#valid?`, for example `model.valid(:custom_context)`.
  At the same time, it accepts `options[:context]` in `#save(**options)`, such as `model.save(context: :custom_context)`.
  However, this is a convenience support to unify the interface, not a positive one.

## [0.9.0] - 2025-03-16

- removed `persisted_flag_callback_control` support.
- Omitted `:private` option from `delegate_attribute` because, assuming the
  behavior and use cases of `ActiveModel::Attributes.attribute`, making it private is unnecessary.
- Added the URL for the sample application to the README

## [0.8.0] - 2025-02-22

- changed `persisted_flag_callback_control` default from `false` to `true`.
- adjusted to save errors as soon as an invalid is found.
- drop support rails 6.1.x.

## [0.7.0] - 2025-02-12

- rename ActiveRecordCompose::InnerModel to ActiveRecordCompose::WrappedModel
- rename ActiveRecordCompose::InnerModelCollection to ActiveRecordCompose::ComposedCollection
- A new callback control flag, `persisted_flag_callback_control`, has been defined.
  Currently, the default value is false, which does not change the existing behavior, but it will be deprecated in the future.
  When the flag is set to true, the behavior will be almost the same as the callback sequence in ActiveRecord.
  ([#11](https://github.com/hamajyotan/active_record_compose/issues/11))

## [0.6.3] - 2025-01-31

- fix: type error in `ActiveRecordCompose::Model` subclass definitions.
- fixed type errors in subclass callback definitions, etc.
- doc: more detailed gem desciption.
- rewrite readme.

## [0.6.2] - 2025-01-04

- fix: `delegate_attribute` defined in a subclass had an unintended side effect on the superclass.
- support ruby 3.4.x
- refactor: remove some `steep:ignore` by private rbs.
- refactor: place definitions that you don't want to be used much in private rbs.
- make `DelegateAttribute` dependent on `ActiveModel::Attributes` since it will not change in practice.

## [0.6.1] - 2024-12-23

- refactor: reorganize the overall structure of the test. Change from rspec to minitest
- ci: fix CI for rails new version.

## [0.6.0] - 2024-11-11

- refactor: limit the scope of methods needed only for internal library purposes.
- support rails 8.0.x
- add optional value `if` to exclude from save (or destroy).

## [0.5.0] - 2024-10-09

- remove `:context` option. use `:destroy` option instead.
- remove `:destroy` option from `InnerModelCollection#destroy`.

## [0.4.1] - 2024-09-20

- Omitted optional argument for `InnerModelCollection#destroy`.
  `InnerModel` equivalence is always performed based on the instance of the inner `model`.
  Since there are no use cases that depend on the original behavior.

## [0.4.0] - 2024-09-15

- support `destrpy` option. and deprecated `context` option.
  `:context` will be removed in 0.5.0. Use `:destroy`  option instead.
  for example,
  - `models.push(model, context: :destroy)` is replaced by `models.push(model, destroy: true)`
  - `models.push(model, context: -> { foo? ? :destroy : :save })` is replaced by `models.push(model, destroy: -> { foo? })`
  - `models.push(model, context: ->(m) { m.bar? ? :destroy : :save })` is replaced by `models.push(model, destroy: ->(m) { m.bar? })`
- `destroy` option can now be specified with a `Symbol` representing the method name.

## [0.3.4] - 2024-09-01

- ci: removed sqlite3 version specifing for new AR.
- `delegate_attribute` options are now specific and do not accept `prefix`

## [0.3.3] - 2024-06-24

- use steep:ignore

## [0.3.2] - 2024-04-10

- support `ActiveRecord::Base#with_connection`
- rbs maintained.
- relax context proc arity.

## [0.3.1] - 2024-03-17

- purge nodoc definitions from type signature
- support `ActiveRecord::Base#lease_connection`

## [0.3.0] - 2024-02-24

- strictify type checking
- testing with CI even in the head version of rails
- consolidate the main process of saving into the `#save` method
- leave transaction control to ActiveRecord::Transactions
- execution of `before_commit`, `after_commit` and `after_rollback` hook is delayed until after the database commit (or rollback).

## [0.2.1] - 2024-01-31

- in `#save` (without bang), `ActiveRecord::RecordInvalid` error is not passed outward.

## [0.2.0] - 2024-01-21

- add i18n doc.
- add sig/
- add typecheck for ci.

## [0.1.8] - 2024-01-16

- avoid executing `#save!` from `Model#save`
- on save, ignore nil elements from models.

## [0.1.7] - 2024-01-15

- remove `add_development_dependency` from gemspec
- add spec for DelegateAttribute module
- add and refactor doc.

## [0.1.6] - 2024-01-14

- add doc for `#save` and `#save!`.
- implement `#save` for symmetry with `#save!`
- add `InnerModel#initialize` doc.

## [0.1.5] - 2024-01-11

- when invalid, raises ActiveRecord::RecordInvalid on #save!

## [0.1.4] - 2024-01-10

- remove uniquely defined exception class.

## [0.1.3] - 2024-01-09

- fix documentation uri.

## [0.1.2] - 2024-01-09

- fix and add doc.
- add development dependency
- avoid instance variable name conflict (`@models` to `@__models`)
- add #empty?, #clear to InnerModelCollection
- add #delete to InnerModelCollection

## [0.1.1] - 2024-01-08

- fix 0.1.0 release date.
- add doc.
- Make it easier for application developers to work with `#models`

## [0.1.0] - 2024-01-06

- Initial release
