#!/usr/bin/env python3
"""plan_sources.py respects trips/trips.yaml in the home cities (filters.yaml → respect_trips).

    python3 plugins/knowledge-base-suite/tests/test_plan_sources_trips.py
"""
import os
import sys
import tempfile
import unittest
from datetime import date

import yaml

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "skills", "plan-manager", "scripts"))
import plan_sources as ps  # noqa: E402

CITIES = {
    "manizales": {"label": "Manizales", "country": "CO", "scope": "everyday"},
    "medellin": {"label": "Medellín", "country": "CO", "scope": "big-only"},
    "bogota": {"label": "Bogotá", "country": "CO", "scope": "big-only"},
    "barcelona": {"label": "Barcelona", "country": "ES", "scope": "trip-only"},
}
TRIPS = {"updated": "2026-12-01", "trips": [
    {"id": "barcelona-2026-12", "city": "barcelona", "from": "2026-12-27", "to": "2027-02-02", "note": ""}]}
SOURCES = {"tuboleta": {"name": "TuBoleta", "method": "api", "fetcher": "tuboleta", "big_events": True,
                        "cities": ["manizales", "medellin", "bogota"]},
           "agenda-bcn": {"name": "Agenda BCN", "method": "api", "fetcher": "jsonld", "cities": ["barcelona"]}}
CATEGORIES = {"concert": {"label": "Concierto", "type": "show"}, "festival": {"label": "Festival", "type": "show"},
              "other": {"label": "Otro", "type": "other"}}


def make_kb(filters=None):
    root = tempfile.mkdtemp(prefix="kb-trips-")
    files = {"plans/_system/cities.yaml": CITIES, "plans/_system/categories.yaml": CATEGORIES,
             "plans/_system/tags.yaml": {}, "plans/trips/trips.yaml": TRIPS,
             "plans/sources/items.yaml": SOURCES, "plans/ideas/filters.yaml": filters or {}}
    for rel, data in files.items():
        path = os.path.join(root, rel)
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "w", encoding="utf-8") as f:
            yaml.safe_dump(data, f, allow_unicode=True)
    return ps.KB(root)


def run(kb, today, source, events):
    """Place raw events as `fetch` does; return the report."""
    report = {"candidates": [], "known": [], "filtered": [], "out_of_window": 0}
    wins = ps.windows(kb, today)
    cities, swins = ps.source_windows(kb, kb.sources[source], wins, today)
    for e in events:
        c = ps.cand(**e)
        c["source"] = source
        ps.process(c, kb, report, cities, swins, wins, kb.sources[source])
    return report


def titles(report):
    return {c["title"] for c in report["candidates"]}


class RespectTrips(unittest.TestCase):
    def test_home_window_stops_the_day_before_the_trip(self):
        kb = make_kb()
        w = ps.windows(kb, date(2026, 12, 10))
        self.assertEqual(w["manizales"], [(date(2026, 12, 10), date(2026, 12, 26), "everyday")])
        self.assertEqual(w["barcelona"], [(date(2026, 12, 27), date(2027, 2, 2), "trip-only")])
        self.assertEqual(w["medellin"][0][1], date(2026, 12, 26))
        self.assertEqual(w["medellin"][1][0], date(2027, 2, 3))

    def test_big_events_window_skips_the_trip(self):
        kb = make_kb()
        today = date(2026, 12, 10)
        _, sw = ps.source_windows(kb, kb.sources["tuboleta"], ps.windows(kb, today), today)
        self.assertEqual([(a, b) for a, b, _ in sw["manizales"]],
                         [(date(2026, 12, 10), date(2026, 12, 26)), (date(2027, 2, 3), date(2027, 4, 9))])

    def test_event_during_trip_dropped_after_trip_kept(self):
        kb = make_kb()
        r = run(kb, date(2027, 1, 5), "tuboleta", [
            {"title": "Feria de Manizales – Corrida", "start": "2027-01-08", "city_text": "Manizales",
             "category": "festival"},
            {"title": "Concierto Estadio Palogrande", "start": "2027-04-24", "city_text": "Manizales",
             "category": "concert"},
        ])
        self.assertNotIn("Feria de Manizales – Corrida", titles(r))
        self.assertIn("Concierto Estadio Palogrande", titles(r))

    def test_candidate_filter_by_dates(self):
        kb = make_kb()
        base = {"city": "manizales"}
        self.assertEqual(ps.trip_away(dict(base, start="2027-01-08"), kb), "barcelona-2026-12")
        self.assertIsNone(ps.trip_away(dict(base, start="2027-04-24"), kb))
        # every session inside the trip → away; one session outside → kept
        self.assertTrue(ps.trip_away(dict(base, sessions=[{"start": "2027-01-08T19:00:00-05:00"},
                                                           {"start": "2027-01-09"}]), kb))
        self.assertIsNone(ps.trip_away(dict(base, sessions=[{"start": "2027-01-08"}, {"start": "2027-02-05"}]), kb))
        # windows: inside → away; crossing the trip's end → kept
        self.assertTrue(ps.trip_away(dict(base, available_from="2027-01-02", available_until="2027-01-20"), kb))
        self.assertIsNone(ps.trip_away(dict(base, available_from="2027-01-20", available_until="2027-02-10"), kb))
        # the trip's own city is never away, undated events are kept
        self.assertIsNone(ps.trip_away({"city": "barcelona", "start": "2027-01-08"}, kb))
        self.assertIsNone(ps.trip_away(base, kb))

    def test_filter_reports_reason_for_sessions_inside_trip(self):
        kb = make_kb()
        r = run(kb, date(2026, 12, 10), "tuboleta", [
            {"title": "Feria de Manizales – Desfile", "start": "2026-12-20", "end": "2026-12-22",
             "city_text": "Manizales", "category": "festival", "available_until": None},
        ])
        self.assertIn("Feria de Manizales – Desfile", titles(r))       # dates before the trip: kept
        c = ps.cand(title="Feria – Cabalgata", city="manizales", category="festival",
                    available_from="2027-01-03", available_until="2027-01-10")
        c["source"] = "tuboleta"
        report = {"candidates": [], "known": [], "filtered": [], "out_of_window": 0}
        wins = ps.windows(kb, date(2026, 12, 10))
        cities, swins = ps.source_windows(kb, kb.sources["tuboleta"], wins, date(2026, 12, 10))
        ps.process(c, kb, report, cities, swins, wins, kb.sources["tuboleta"])
        self.assertEqual(report["filtered"][0]["reason"], "respect_trips: de viaje (barcelona-2026-12)")

    def test_respect_trips_false_restores_old_windows(self):
        kb = make_kb({"respect_trips": False})
        w = ps.windows(kb, date(2026, 12, 10))
        self.assertEqual(w["manizales"], [(date(2026, 12, 10), date(2026, 12, 31), "everyday")])
        self.assertIsNone(ps.trip_away({"city": "manizales", "start": "2027-01-08"}, kb))


if __name__ == "__main__":
    unittest.main()
