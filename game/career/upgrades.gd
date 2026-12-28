class_name Upgrades
extends RefCounted
## What the parts bought in the career do to a vehicle. They change its real description, so the physics, the
## sound and the dials all follow; nothing is added on top.


## A copy of a vehicle's description with parts fitted: {engine: 2, tyres: 1, ...}.
static func apply(spec: Dictionary, fitted: Dictionary) -> Dictionary:
	var any := false
	for part: String in fitted:
		any = any or int(fitted[part]) > 0
	if not any:
		return spec
	var s := spec.duplicate(true)
	var engine := int(fitted.get("engine", 0))
	if engine > 0:
		var curve: Array = s["torque_curve"]
		for i in range(1, curve.size(), 2):
			curve[i] = float(curve[i]) * (1.0 + 0.08 * engine)
		s["clutch_capacity"] = float(s["clutch_capacity"]) * (1.0 + 0.08 * engine)
	var brakes := int(fitted.get("brakes", 0))
	if brakes > 0:
		s["brake_torque"] = float(s["brake_torque"]) * (1.0 + 0.09 * brakes)
	var tyres := int(fitted.get("tyres", 0))
	if tyres > 0:
		for key: String in ["tyre_mu", "tyre_mu_rear"]:
			if s.has(key):
				s[key] = float(s[key]) * (1.0 + 0.035 * tyres)
	var tank := int(fitted.get("tank", 0))
	if tank > 0 and s.has("tank"):
		s["tank"] = float(s["tank"]) * (1.0 + 0.25 * tank)
	var comfort := int(fitted.get("comfort", 0))
	if comfort > 0:
		for key: String in ["ride_freq_front", "ride_freq_rear"]:
			s[key] = float(s[key]) * (1.0 - 0.05 * comfort)
		s["damping_ratio"] = minf(float(s["damping_ratio"]) * (1.0 + 0.06 * comfort), 0.95)
	s["comfort"] = comfort
	return s
