"""pytest entry point: builds each module with Icarus and runs its cocotb test."""
import pathlib, sys, pytest
from cocotb_tools.runner import get_runner

ROOT = pathlib.Path(__file__).resolve().parents[2]
SRC = sorted(str(p) for p in (ROOT / "rtl").glob("*/*.sv"))
sys.path[:0] = [str(ROOT / "scripts"), str(ROOT / "verification" / "cocotb")]

UNITS = [
    ("alu", "test_alu", {}), ("branch_unit", "test_branch", {}), ("instruction_decoder", "test_decoder", {}),
    ("immediate_generator", "test_immgen", {}), ("control_unit", "test_control", {}),
    ("register_file", "test_regfile", {}), ("ecc_encoder", "test_ecc_encoder", {}),
    ("ecc_decoder", "test_ecc_decoder", {}), ("ecc_register_file", "test_ecc_regfile", {}),
    ("ecc_data_memory", "test_ecc_dmem", {"DEPTH": 32}), ("instruction_protection", "test_iprot", {}),
    ("datapath_checker", "test_datapath_checker", {}), ("hazard_detection", "test_hazard", {}),
    ("forwarding_unit", "test_forwarding", {}), ("recovery_controller", "test_recovery", {}),
    ("fault_injector", "test_fault_injector", {}), ("performance_counters", "test_perf", {}),
]

@pytest.mark.parametrize("top,module,params", UNITS, ids=[u[0] for u in UNITS])
def test_unit(top, module, params):
    runner = get_runner("icarus")
    build = ROOT / "build" / "unit" / top
    runner.build(sources=SRC, includes=[ROOT / "rtl"], hdl_toplevel=top, build_dir=build,
                 parameters=params, build_args=["-g2012"], timescale=("1ns", "1ps"), always=True)
    res = runner.test(hdl_toplevel=top, test_module=module, build_dir=build,
                      test_dir=ROOT / "verification" / "cocotb", results_xml=str(build / "results.xml"),
                      log_file=str(build / "sim.log"), seed=1234)
    from cocotb_tools.check_results import get_results
    total, failed = get_results(res)
    assert total > 0 and failed == 0
