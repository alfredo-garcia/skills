#!/usr/bin/env python3
"""plan_sources.py keeps the dates of open films (proposed / wishlist) up to date.

    python3 plugins/knowledge-base-suite/tests/test_plan_sources_films.py
"""
import json
import os
import sys
import tempfile
import unittest
from datetime import date

import yaml

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "skills", "plan-manager", "scripts"))
import plan_sources as ps  # noqa: E402

TODAY = date(2026, 12, 17)
CITIES = {"manizales": {"label": "Manizales", "country": "CO", "scope": "everyday"}}
SOURCES = {"cinepolis-manizales": {"name": "Cinépolis", "method": "api", "fetcher": "cinepolis",
                                   "cities": ["manizales"]}}
CATEGORIES = {"cinema": {"label": "Cine", "type": "show"}, "concert": {"label": "Concierto", "type": "show"},
              "other": {"label": "Otro", "type": "other"}}


def plan(pid, title, status, category="cinema", **extra):
    fm = {"id": pid, "domain": "ideas", "created": "2026-11-01T10:00:00-05:00",
          "updated": "2026-11-01T10:00:00-05:00", "report_status": "notified", "title": title,
          "category": category, "timing": "dated", "audience": ["couple"], "tags": [], "status": status,
          "priority": "normal", "city": "manizales",
          "source": {"type": "chat", "url": "", "found": "2026-11-01", "original": None}}
    fm.update(extra)
    return fm


PLANS = [
    plan("avatar-fuego-y-ceniza", "Avatar: Fuego y ceniza", "wishlist"),
    plan("zootopia-2", "Zootopia 2", "proposed", available_from="2027-01-10"),
    plan("wicked-por-siempre", "Wicked: Por siempre", "wishlist", available_from="2026-12-01"),
    plan("la-sustancia", "La sustancia", "discarded", discard_reason="terror"),
    plan("frankenstein", "Frankenstein", "scheduled", scheduled={"start": "2026-12-20", "end": None}),
    plan("concierto-karol-g", "Karol G", "proposed", category="concert",
         sessions=[{"start": "2027-03-01T20:00:00-05:00", "end": None, "note": ""}]),
]


def make_kb():
    root = tempfile.mkdtemp(prefix="kb-films-")
    files = {"plans/_system/cities.yaml": CITIES, "plans/_system/categories.yaml": CATEGORIES,
             "plans/_system/tags.yaml": {}, "plans/trips/trips.yaml": {"trips": []},
             "plans/sources/items.yaml": SOURCES, "plans/ideas/filters.yaml": {},
             "_profile.yaml": {"timezone": "America/Bogota"}}
    for rel, data in files.items():
        path = os.path.join(root, rel)
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "w", encoding="utf-8") as f:
            yaml.safe_dump(data, f, allow_unicode=True)
    items = os.path.join(root, "plans", "ideas", "items")
    os.makedirs(items)
    index = {}
    for p in PLANS:
        with open(os.path.join(items, p["id"] + ".md"), "w", encoding="utf-8") as f:
            f.write("---\n" + yaml.safe_dump(p, allow_unicode=True, sort_keys=False) + "---\n\nNotas.\n")
        index[p["id"]] = {"report_status": "notified", "created": p["created"], "updated": p["updated"],
                          "title": p["title"]}
    with open(os.path.join(root, "plans", "ideas", "index.json"), "w", encoding="utf-8") as f:
        json.dump(index, f)
    return root, ps.KB(root)


def run(kb, events, source="cinepolis-manizales"):
    report = {"today": TODAY.isoformat(), "candidates": [], "known": [], "filtered": [], "out_of_window": 0}
    wins = ps.windows(kb, TODAY)
    cities, swins = ps.source_windows(kb, kb.sources[source], wins, TODAY)
    for e in events:
        c = ps.cand(**e)
        c["source"] = source
        ps.process(c, kb, report, cities, swins, wins, kb.sources[source])
    return report


def on_disk(root, pid):
    return ps.front_matter(os.path.join(root, "plans", "ideas", "items", pid + ".md"))


class FilmDates(unittest.TestCase):
    def setUp(self):
        self.root, self.kb = make_kb()

    def test_open_film_showing_today_gets_only_from(self):
        r = run(self.kb, [{"title": "AVATAR: FUEGO Y CENIZA", "start": TODAY, "category": "cinema"}])
        p = on_disk(self.root, "avatar-fuego-y-ceniza")
        self.assertEqual(str(p["available_from"]), "2026-12-17")
        self.assertNotIn("available_until", p)
        self.assertEqual(p["status"], "wishlist")
        self.assertNotEqual(p["updated"], "2026-11-01T10:00:00-05:00")
        self.assertEqual(r["candidates"], [])                     # not proposed again
        self.assertEqual(r["dates_updated"][0]["plan"], "avatar-fuego-y-ceniza")
        with open(os.path.join(self.root, "plans", "ideas", "index.json")) as f:
            self.assertNotEqual(json.load(f)["avatar-fuego-y-ceniza"]["updated"], "2026-11-01T10:00:00-05:00")
        self.assertEqual(p.get("source", {}).get("type"), "chat")  # nested fields kept

    def test_future_release_date_moves_even_out_of_window(self):
        run(self.kb, [{"title": "Zootopia 2", "start": "2027-02-14", "category": "cinema"}])
        self.assertEqual(str(on_disk(self.root, "zootopia-2")["available_from"]), "2027-02-14")

    def test_end_only_when_the_source_gives_it(self):
        run(self.kb, [{"title": "Avatar: fuego y ceniza", "start": TODAY, "end": "2027-01-15", "category": "cinema"}])
        p = on_disk(self.root, "avatar-fuego-y-ceniza")
        self.assertEqual(str(p["available_until"]), "2027-01-15")

    def test_film_already_on_keeps_its_start(self):
        r = run(self.kb, [{"title": "Wicked: por siempre", "start": TODAY, "category": "cinema"}])
        self.assertEqual(str(on_disk(self.root, "wicked-por-siempre")["available_from"]), "2026-12-01")
        self.assertFalse(r.get("dates_updated"))

    def test_discarded_and_scheduled_films_untouched_and_not_reproposed(self):
        r = run(self.kb, [{"title": "La sustancia", "start": TODAY, "category": "cinema"},
                          {"title": "Frankenstein", "start": TODAY, "category": "cinema"}])
        self.assertNotIn("available_from", on_disk(self.root, "la-sustancia"))
        self.assertNotIn("available_from", on_disk(self.root, "frankenstein"))
        self.assertEqual(r["candidates"], [])
        self.assertEqual({k["plan"] for k in r["known"]}, {"la-sustancia", "frankenstein"})

    def test_films_without_dates_listed_until_found(self):
        self.assertEqual([f["plan"] for f in ps.films_without_dates(self.kb)], ["avatar-fuego-y-ceniza"])
        run(self.kb, [{"title": "Avatar: fuego y ceniza", "start": TODAY, "category": "cinema"}])
        self.assertEqual(ps.films_without_dates(self.kb), [])

    def test_other_categories_still_need_matching_dates(self):
        r = run(self.kb, [{"title": "Karol G", "start": "2026-12-20", "category": "concert",
                           "city": "manizales"}], )
        self.assertEqual([c["title"] for c in r["candidates"]], ["Karol G"])


class FilmLeavesCartelera(unittest.TestCase):
    """A full cartelera read without an open film that was already on → available_until = yesterday."""

    def setUp(self):
        self.root, self.kb = make_kb()

    def fetch(self, films):
        ps.FETCHERS["cinepolis"] = lambda src, prm, ctx: {"candidates": [
            ps.cand(title=t, start=TODAY, category="cinema", city="manizales") for t in films]}
        try:
            return ps.cmd_fetch(self.kb, TODAY, None)
        finally:
            ps.FETCHERS["cinepolis"] = ps.f_cinepolis

    def test_missing_film_closed_yesterday(self):
        r = self.fetch(["Avatar: fuego y ceniza"])
        p = on_disk(self.root, "wicked-por-siempre")
        self.assertEqual(str(p["available_from"]), "2026-12-01")
        self.assertEqual(str(p["available_until"]), "2026-12-16")
        self.assertIn("wicked-por-siempre", {d["plan"] for d in r["dates_updated"]})
        # a future release (not on yet) is never closed
        self.assertNotIn("available_until", on_disk(self.root, "zootopia-2"))

    def test_film_still_showing_stays_open(self):
        self.fetch(["Wicked: por siempre"])
        self.assertNotIn("available_until", on_disk(self.root, "wicked-por-siempre"))

    def test_empty_or_failed_cartelera_closes_nothing(self):
        self.fetch([])
        self.assertNotIn("available_until", on_disk(self.root, "wicked-por-siempre"))


if __name__ == "__main__":
    unittest.main()
