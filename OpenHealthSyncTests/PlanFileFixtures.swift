//
//  PlanFileFixtures.swift
//  OpenHealthSyncTests
//
//  Plans as an assistant writes them from a briefing, for the importer
//  (WithoutServer/PlanFile.swift). The runner, the race and every figure are
//  made up.
//

import Foundation

enum PlanFileFixtures {
    /// One session as the format has it.
    static let easyStep = #"{"purpose":"work","goal":{"type":"distance","value":5,"unit":"kilometers"},"alert":{"type":"heartRateZone","zone":2}}"#

    /// A plan of four weeks from Monday 4 January 2027, with a session of one
    /// block on each of the days.
    static func plan(
        days: [String] = ["2027-01-05"], step: String = easyStep, count: Int? = nil, name: String = "Made-up plan",
        version: Int = 1, activity: String = "running", beside: String = "", start: String = "2027-01-04"
    ) -> String {
        let workouts = days.enumerated().map { index, day in
            """
            {"activity_type":"\(activity)","display_name":"Easy \(index + 1)","location":"outdoor","scheduled_date":"\(day)",
             "description":"Relaxed."\(beside),"blocks":[{"iterations":1,"steps":[\(step)]}]}
            """
        }
        return """
        {"format":"loopback-plan","format_version":\(version),"briefing_id":"LB-TEST",
         "plan":{"name":"\(name)","activity_type":"running","start_date":"\(start)","end_date":"2027-01-31",
                 "description":"Four easy weeks.",
                 "metadata":{"phases":[{"name":"Base","weeks":[1,2,3,4],"focus":"Easy running"}],
                             "goals":[{"type":"race","name":"Meadow 10K","race_date":"2027-01-31","distance":"10k","target_time":"0:55:00","priority":"A"}]}},
         "workouts":[\(workouts.joined(separator: ","))],
         "workout_count":\(count ?? days.count)}
        """
    }

    /// What Claude wrote on an iPhone from a briefing for a made-up runner,
    /// as it came off the clipboard on 27 December 2026: a line the app put
    /// before it, a field the format doesn't have, 16 sessions.
    static let fromAPhone = #"""
document:
{
  "format": "loopback-plan",
  "format_version": 1,
  "briefing_id": "LB-7F3K",
  "plan": {
    "name": "Meadow Half Marathon 1:52",
    "activity_type": "running",
    "start_date": "2026-12-28",
    "end_date": "2027-03-21",
    "description": "This plan builds you from your current 30 km a week to a 47 km peak in week 10, with lighter weeks in weeks 4 and 8 and a two-week taper. The main fast session is on Wednesday, away from Thursday strength; the only other hard day is some Sundays, when the long run includes race pace. Your goal is ambitious but possible: 1:52:00 is about 5:19/km, your 5 km race points to about 1:52, and your 10 km points to about 1:55. We should look at the target again around week 8. Threshold pace is 5:07-5:16/km and intervals are 4:48-4:58/km, both set from those two efforts. The first weeks are nearer 90% easy than 80%, so that fast running grows gradually for your Achilles; the share of race pace rises from week 5. Easy means zone 2, which I estimate at 132-146 bpm for you, so check that the zones on your watch are close to that. Race week shows 33.1 km because it includes the race; the three runs before it add up to only 12 km. If your Achilles hurts or is stiff in the morning, skip the fast running and tell me before you go on.",
    "metadata": {
      "goals": [
        {
          "type": "race",
          "name": "Meadow Half Marathon",
          "race_date": "2027-03-21",
          "distance": "half_marathon",
          "target_time": "1:52:00",
          "priority": "A"
        }
      ],
      "guardrails": {
        "max_sessions_per_week": 4,
        "max_weekly_km": 47
      },
      "metadata_note": null,
      "phases": [
        {
          "name": "Base",
          "weeks": [1, 2, 3, 4],
          "focus": "Settle into four runs a week, lengthen the long run to 15.5 km and bring fast running back in small amounts. Week 4 is lighter."
        },
        {
          "name": "Build",
          "weeks": [5, 6, 7, 8],
          "focus": "Longer threshold work on Wednesday and more race pace inside the long run, which reaches 17.5 km. Week 8 is lighter and is the moment to review the target time."
        },
        {
          "name": "Peak",
          "weeks": [9, 10],
          "focus": "The two biggest weeks, with long runs of 18 and 18.5 km and the longest stretches at race pace."
        },
        {
          "name": "Taper",
          "weeks": [11, 12],
          "focus": "Much less distance, still four runs a week, with short pieces at race pace. Only easy running in the last days before the race."
        }
      ],
      "weeks": [
        {"week": 1, "start_date": "2026-12-28", "km": 33, "long_run_km": 13},
        {"week": 2, "start_date": "2027-01-04", "km": 36, "long_run_km": 14},
        {"week": 3, "start_date": "2027-01-11", "km": 39, "long_run_km": 15.5},
        {"week": 4, "start_date": "2027-01-18", "km": 27, "long_run_km": 10.5},
        {"week": 5, "start_date": "2027-01-25", "km": 38, "long_run_km": 15},
        {"week": 6, "start_date": "2027-02-01", "km": 41, "long_run_km": 16},
        {"week": 7, "start_date": "2027-02-08", "km": 44, "long_run_km": 17.5},
        {"week": 8, "start_date": "2027-02-15", "km": 31, "long_run_km": 12},
        {"week": 9, "start_date": "2027-02-22", "km": 45, "long_run_km": 18},
        {"week": 10, "start_date": "2027-03-01", "km": 47, "long_run_km": 18.5},
        {"week": 11, "start_date": "2027-03-08", "km": 26, "long_run_km": 10},
        {"week": 12, "start_date": "2027-03-15", "km": 33.1, "long_run_km": 21.1}
      ]
    }
  },
  "workouts": [
    {
      "activity_type": "running",
      "display_name": "Easy 6.5 km",
      "location": "outdoor",
      "scheduled_date": "2026-12-29",
      "description": "A relaxed start to the plan. Stay in zone 2 and keep it slow enough to talk.",
      "blocks": [
        {
          "iterations": 1,
          "steps": [
            {"purpose": "work", "goal": {"type": "distance", "value": 6.5, "unit": "kilometers"}, "alert": {"type": "heartRateZone", "zone": 2}}
          ]
        }
      ]
    },
    {
      "activity_type": "running",
      "display_name": "3 x 1 km threshold",
      "location": "outdoor",
      "scheduled_date": "2026-12-30",
      "description": "Three controlled kilometres at 5:07-5:16/km with 400 m of easy jogging after each. You should finish feeling you could do one more.",
      "warmup": {"goal": {"type": "distance", "value": 2, "unit": "kilometers"}, "alert": {"type": "heartRateZone", "zone": 2}},
      "blocks": [
        {
          "iterations": 3,
          "steps": [
            {"purpose": "work", "goal": {"type": "distance", "value": 1, "unit": "kilometers"}, "alert": {"type": "speed", "min": 3.16, "max": 3.26, "unit": "metersPerSecond"}},
            {"purpose": "recovery", "goal": {"type": "distance", "value": 400, "unit": "meters"}}
          ]
        }
      ],
      "cooldown": {"goal": {"type": "distance", "value": 1.3, "unit": "kilometers"}}
    },
    {
      "activity_type": "running",
      "display_name": "Easy 6 km",
      "location": "outdoor",
      "scheduled_date": "2027-01-01",
      "description": "Easy New Year's run, the morning after strength training. Let your legs loosen up and ignore the pace.",
      "blocks": [
        {
          "iterations": 1,
          "steps": [
            {"purpose": "work", "goal": {"type": "distance", "value": 6, "unit": "kilometers"}, "alert": {"type": "heartRateZone", "zone": 2}}
          ]
        }
      ]
    },
    {
      "activity_type": "running",
      "display_name": "Long run 13 km",
      "location": "outdoor",
      "scheduled_date": "2027-01-03",
      "description": "All easy, about the same length as your last long run. Slow down on hills to stay in zone 2.",
      "blocks": [
        {
          "iterations": 1,
          "steps": [
            {"purpose": "work", "goal": {"type": "distance", "value": 13, "unit": "kilometers"}, "alert": {"type": "heartRateZone", "zone": 2}}
          ]
        }
      ]
    },
    {
      "activity_type": "running",
      "display_name": "Easy 7.5 km",
      "location": "outdoor",
      "scheduled_date": "2027-01-05",
      "description": "Easy running in zone 2. Save your legs for tomorrow's intervals.",
      "blocks": [
        {
          "iterations": 1,
          "steps": [
            {"purpose": "work", "goal": {"type": "distance", "value": 7.5, "unit": "kilometers"}, "alert": {"type": "heartRateZone", "zone": 2}}
          ]
        }
      ]
    },
    {
      "activity_type": "running",
      "display_name": "6 x 400 m",
      "location": "outdoor",
      "scheduled_date": "2027-01-06",
      "description": "Short repeats around your 5 km pace, 4:48-4:58/km, with 300 m of easy jogging after each. Build into each one smoothly, and switch to easy running if your Achilles complains.",
      "warmup": {"goal": {"type": "distance", "value": 2, "unit": "kilometers"}, "alert": {"type": "heartRateZone", "zone": 2}},
      "blocks": [
        {
          "iterations": 6,
          "steps": [
            {"purpose": "work", "goal": {"type": "distance", "value": 400, "unit": "meters"}, "alert": {"type": "speed", "min": 3.36, "max": 3.47, "unit": "metersPerSecond"}},
            {"purpose": "recovery", "goal": {"type": "distance", "value": 300, "unit": "meters"}}
          ]
        }
      ],
      "cooldown": {"goal": {"type": "distance", "value": 1.3, "unit": "kilometers"}}
    },
    {
      "activity_type": "running",
      "display_name": "Easy 7 km",
      "location": "outdoor",
      "scheduled_date": "2027-01-08",
      "description": "Recovery between Wednesday's intervals and Sunday's long run. Keep it truly easy.",
      "blocks": [
        {
          "iterations": 1,
          "steps": [
            {"purpose": "work", "goal": {"type": "distance", "value": 7, "unit": "kilometers"}, "alert": {"type": "heartRateZone", "zone": 2}}
          ]
        }
      ]
    },
    {
      "activity_type": "running",
      "display_name": "Long 14 km, race pace",
      "location": "outdoor",
      "scheduled_date": "2027-01-10",
      "description": "Run 11 km easy, then 2 km at half marathon pace (5:15-5:23/km), and finish with 1 km easy. This is your first feel of race pace on tired legs, so do not go faster.",
      "blocks": [
        {
          "iterations": 1,
          "steps": [
            {"purpose": "work", "goal": {"type": "distance", "value": 11, "unit": "kilometers"}, "alert": {"type": "heartRateZone", "zone": 2}},
            {"purpose": "work", "goal": {"type": "distance", "value": 2, "unit": "kilometers"}, "alert": {"type": "speed", "min": 3.1, "max": 3.17, "unit": "metersPerSecond"}}
          ]
        }
      ],
      "cooldown": {"goal": {"type": "distance", "value": 1, "unit": "kilometers"}}
    },
    {
      "activity_type": "running",
      "display_name": "Easy 7.5 km",
      "location": "outdoor",
      "scheduled_date": "2027-01-12",
      "description": "Easy running after Sunday's long run. If your legs feel heavy, go slower rather than shorter.",
      "blocks": [
        {
          "iterations": 1,
          "steps": [
            {"purpose": "work", "goal": {"type": "distance", "value": 7.5, "unit": "kilometers"}, "alert": {"type": "heartRateZone", "zone": 2}}
          ]
        }
      ]
    },
    {
      "activity_type": "running",
      "display_name": "3 x 1.2 km threshold",
      "location": "outdoor",
      "scheduled_date": "2027-01-13",
      "description": "The same pace as week 1, 5:07-5:16/km, with slightly longer repeats and 400 m of easy jogging after each. Aim for three even repeats.",
      "warmup": {"goal": {"type": "distance", "value": 2, "unit": "kilometers"}, "alert": {"type": "heartRateZone", "zone": 2}},
      "blocks": [
        {
          "iterations": 3,
          "steps": [
            {"purpose": "work", "goal": {"type": "distance", "value": 1.2, "unit": "kilometers"}, "alert": {"type": "speed", "min": 3.16, "max": 3.26, "unit": "metersPerSecond"}},
            {"purpose": "recovery", "goal": {"type": "distance", "value": 400, "unit": "meters"}}
          ]
        }
      ],
      "cooldown": {"goal": {"type": "distance", "value": 1.7, "unit": "kilometers"}}
    },
    {
      "activity_type": "running",
      "display_name": "Easy 7.5 km",
      "location": "outdoor",
      "scheduled_date": "2027-01-15",
      "description": "Easy zone 2 running, so that you are fresh for Sunday, the longest run so far.",
      "blocks": [
        {
          "iterations": 1,
          "steps": [
            {"purpose": "work", "goal": {"type": "distance", "value": 7.5, "unit": "kilometers"}, "alert": {"type": "heartRateZone", "zone": 2}}
          ]
        }
      ]
    },
    {
      "activity_type": "running",
      "display_name": "Long 15.5 km, race pace",
      "location": "outdoor",
      "scheduled_date": "2027-01-17",
      "description": "Run 12.5 km easy, then 2 km at 5:15-5:23/km and 1 km easy. The distance is the main thing today, so if you are tired, run the 2 km easy as well.",
      "blocks": [
        {
          "iterations": 1,
          "steps": [
            {"purpose": "work", "goal": {"type": "distance", "value": 12.5, "unit": "kilometers"}, "alert": {"type": "heartRateZone", "zone": 2}},
            {"purpose": "work", "goal": {"type": "distance", "value": 2, "unit": "kilometers"}, "alert": {"type": "speed", "min": 3.1, "max": 3.17, "unit": "metersPerSecond"}}
          ]
        }
      ],
      "cooldown": {"goal": {"type": "distance", "value": 1, "unit": "kilometers"}}
    },
    {
      "activity_type": "running",
      "display_name": "Easy 5 km",
      "location": "outdoor",
      "scheduled_date": "2027-01-19",
      "description": "The start of your lighter week. Short and relaxed, so that the last three weeks can sink in.",
      "blocks": [
        {
          "iterations": 1,
          "steps": [
            {"purpose": "work", "goal": {"type": "distance", "value": 5, "unit": "kilometers"}, "alert": {"type": "heartRateZone", "zone": 2}}
          ]
        }
      ]
    },
    {
      "activity_type": "running",
      "display_name": "3 x 800 m threshold",
      "location": "outdoor",
      "scheduled_date": "2027-01-20",
      "description": "A little quality to stay sharp: 5:07-5:16/km with 300 m of easy jogging after each. It should feel comfortable, so do not add repeats.",
      "warmup": {"goal": {"type": "distance", "value": 2, "unit": "kilometers"}, "alert": {"type": "heartRateZone", "zone": 2}},
      "blocks": [
        {
          "iterations": 3,
          "steps": [
            {"purpose": "work", "goal": {"type": "distance", "value": 800, "unit": "meters"}, "alert": {"type": "speed", "min": 3.16, "max": 3.26, "unit": "metersPerSecond"}},
            {"purpose": "recovery", "goal": {"type": "distance", "value": 300, "unit": "meters"}}
          ]
        }
      ],
      "cooldown": {"goal": {"type": "distance", "value": 1.2, "unit": "kilometers"}}
    },
    {
      "activity_type": "running",
      "display_name": "Easy 5 km",
      "location": "outdoor",
      "scheduled_date": "2027-01-22",
      "description": "Short and easy in zone 2. Notice how your Achilles feels in the first kilometre.",
      "blocks": [
        {
          "iterations": 1,
          "steps": [
            {"purpose": "work", "goal": {"type": "distance", "value": 5, "unit": "kilometers"}, "alert": {"type": "heartRateZone", "zone": 2}}
          ]
        }
      ]
    },
    {
      "activity_type": "running",
      "display_name": "Long run 10.5 km",
      "location": "outdoor",
      "scheduled_date": "2027-01-24",
      "description": "A shorter long run, all easy, to finish the lighter week fresh. Afterwards, ask me for the next weeks and tell me how these four went.",
      "blocks": [
        {
          "iterations": 1,
          "steps": [
            {"purpose": "work", "goal": {"type": "distance", "value": 10.5, "unit": "kilometers"}, "alert": {"type": "heartRateZone", "zone": 2}}
          ]
        }
      ]
    }
  ],
  "workout_count": 16
}
"""#
}
