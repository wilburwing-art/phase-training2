from contrast_check import blend, hex_to_rgb, ratio


def test_black_on_white_is_21():
    assert round(ratio(hex_to_rgb("FFFFFF"), hex_to_rgb("000000")), 2) == 21.0


def test_ink3_matches_the_2026_10_31_round():
    ink3, surface, elevated = hex_to_rgb("83868E"), hex_to_rgb("14161A"), hex_to_rgb("1C1F24")
    assert round(ratio(ink3, surface), 2) == 4.97
    assert round(ratio(ink3, elevated), 2) == 4.54


def test_ink3_at_60_percent_over_bg_matches_the_2026_11_10_report():
    ink3, bg = hex_to_rgb("83868E"), hex_to_rgb("0A0B0D")
    # The report rounded the blend to #53555A before taking the ratio.
    mixed = blend(ink3, bg, 0.6)
    assert "".join(f"{round(c * 255):02X}" for c in mixed) == "53555A"
    assert round(ratio(hex_to_rgb("53555A"), bg), 2) == 2.64
