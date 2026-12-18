require "test_helper"

# QueAdapter's options; needs no database.
class QueAdapterOptionsTest < ActiveSupport::TestCase
  def quoted_table(table)
    AtomicAdmin::Jobs::QueAdapter.new(table:).instance_variable_get(:@table)
  end

  test "quotes the table, with or without a schema" do
    assert_equal '"que_jobs"', quoted_table("que_jobs")
    assert_equal '"public"."que_jobs"', quoted_table("public.que_jobs")
    assert_equal '"we""ird"."jobs"', quoted_table('we"ird.jobs')
  end

  test "rejects a table that isn't table or schema.table" do
    ["", ".", "public.", ".que_jobs", "a.b.c", nil].each do |table|
      assert_raises(ArgumentError, table.inspect) { AtomicAdmin::Jobs::QueAdapter.new(table:) }
    end
  end
end
