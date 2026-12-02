defmodule ExIEC61850.ClientReportIndexTest do
  use ExUnit.Case, async: true

  alias ExIEC61850.IEC61850.Client.ClientReport
  alias ExIEC61850.IEC61850.Common.ReportOptions
  alias ExIEC61850.Mms.IsoMms.Common.MmsValue

  test "decodes a sparse report with options and a member access error" do
    options =
      ReportOptions.seq_num() + ReportOptions.data_reference() +
        ReportOptions.conf_rev() + ReportOptions.reason_for_inclusion()

    header = [
      MmsValue.new_visible_string("custom"),
      MmsValue.new_bit_string(10, options),
      MmsValue.new_unsigned(9),
      MmsValue.new_unsigned(7),
      MmsValue.new_bit_string(4, 10)
    ]

    value = MmsValue.new_boolean(true)

    entries = [
      MmsValue.new_visible_string("first"),
      MmsValue.new_visible_string("second"),
      value,
      {:error, 10},
      MmsValue.new_bit_string(6, 1),
      MmsValue.new_bit_string(6, 1)
    ]

    report = ClientReport.from_mms_values("LD/LN.RP.Block", header ++ entries)
    assert report.rpt_id == "custom"
    assert report.seq_num == 9
    assert report.conf_rev == 7
    assert report.indexed_values == [{1, value}, {3, {:error, 10}}]
    assert ClientReport.from_mms_values("LD/LN.RP.Block", header).indexed_values == nil
  end
end
