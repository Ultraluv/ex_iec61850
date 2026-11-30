defmodule ExIEC61850.ModelAndCdcTest do
  use ExUnit.Case, async: true

  alias ExIEC61850.IEC61850.Server.Model
  alias ExIEC61850.IEC61850.Server.Model.{Cdc, ConfigFileParser, DynamicModel}

  test "build dynamic model with CDCs and lookup by object reference" do
    model = DynamicModel.create_ied_model("simpleIO")
    {model, ld} = DynamicModel.create_logical_device("GenericIO", model)
    {ld, ln} = DynamicModel.create_logical_node("GGIO1", ld)
    {ln, _} = Cdc.mv_create("AnIn1", ln, Cdc.option_desc())
    {ln, _} = Cdc.spc_create("SPCSO1", ln)
    ld = %{ld | logical_nodes: [ln]}
    model = %{model | logical_devices: [ld]}

    assert %Model.DataAttribute{type: :float32, fc: :mx} =
             Model.get_model_node_by_object_reference(model, "GenericIO/GGIO1.AnIn1.mag.f")

    assert %Model.DataAttribute{type: :boolean, fc: :co} =
             Model.get_model_node_by_object_reference(model, "GenericIO/GGIO1.SPCSO1.Oper.ctlVal")
  end

  test "parse IEC 61850 .cfg string" do
    cfg =
      "MODEL(testIED){\n  LD(LD0){\n    LN(LLN0){\n      DO(Mod 0){\n        DA(stVal 0 11 0 0 0);\n      }\n    }\n  }\n}\n"

    assert {:ok, %Model.IedModel{name: "testIED"} = model} = ConfigFileParser.parse_string(cfg)

    assert %Model.DataAttribute{fc: :st, type: :enumerated} =
             Model.get_model_node_by_object_reference(model, "LD0/LLN0.Mod.stVal")
  end
end
