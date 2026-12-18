require "test_helper"

class InteractionGroupsTest < ActiveSupport::TestCase
  # Stands in for a jsonform schema class.
  class FormSchema
    def initialize(**); end

    def schema = {}

    def uischema = {}
  end

  def manager
    @manager ||= AtomicAdmin::Interaction::Manager.new
  end

  def keys_and_groups
    manager.resolve.map { |interaction| [interaction[:key], interaction[:group]] }
  end

  test "group tags its interactions and leaves others alone" do
    manager.add(:general, type: :access_control, title: "General")
    manager.group("Access Control") do |group|
      group.add(:admins, type: :access_control, title: "App Admins")
    end

    assert_equal [[:general, nil], [:admins, "Access Control"]], keys_and_groups
    assert_not manager.resolve.first.key?(:group)
  end

  test "a group opened twice is one section at its first position" do
    manager.group("A") { |group| group.add(:a1, type: :access_control) }
    manager.add(:solo, type: :access_control)
    manager.group("A") { |group| group.add(:a2, type: :access_control) }

    assert_equal [:a1, :a2, :solo], manager.resolve.pluck(:key)
  end

  test "ungrouped interactions keep their order around a group" do
    manager.add(:first, type: :access_control)
    manager.group("G") { |group| group.add(:g1, type: :access_control) }
    manager.add(:last, type: :access_control)

    assert_equal [:first, :g1, :last], manager.resolve.pluck(:key)
  end

  test "grouped interactions are still found by key and type" do
    manager.group("Tools") { |group| group.add(:things, type: :readonly, url: ->(**) { "/x" }) }

    assert_equal :things, manager[:things].key
    assert_equal :things, manager.get(:things).key
    assert_equal [:things], manager.for_type(:readonly).map(&:key)
    assert_equal [:things], manager.map { |key, _interaction| key }
  end

  test "subclasses that build their own output still report the group" do
    manager.group("Forms") do |group|
      group.add(:form, type: :jsonform, schema: FormSchema)
      group.add(:launch, type: :launch, launch: ->(**) { "https://example.com" }, aud: "x")
      group.add(:readonly, type: :readonly, url: ->(**) { "/x" })
      group.add(:caps, type: :capabilities, provider: "Object")
      group.add(
        :things,
        type: :resource,
        controller: "AtomicAdmin::V1::SitesController",
        table: {},
        plural: "things",
        singular: "thing",
      )
    end

    assert_equal ["Forms"] * 5, manager.resolve(application_instance: nil).pluck(:group)
  end

  test "groups can't be nested" do
    assert_raises(ArgumentError) do
      manager.group("Outer") { |group| group.group("Inner") { nil } }
    end
  end

  test "group stays out of an interaction's data" do
    manager.group("G") { |group| group.add(:r, type: :readonly, url: ->(**) { "/x" }) }

    assert_not manager[:r].data.key?(:group)
  end
end
