// Same sport required. Confidence 40%, social preference 35%, experience 25%, in every sport.
// Keep in step with fit_score() in supabase/all-sports.sql.
(function (root) {
  function socialFit(a, b) {
    if (a === b) return 1;
    return a === "balanced" || b === "balanced" ? 0.5 : 0;
  }

  // Players look like { confidence, social, experience }.
  function groupScore(me, other) {
    return Math.round(
      40 * (1 - Math.abs(me.confidence - other.confidence) / 4) +
      35 * socialFit(me.social, other.social) +
      25 * Math.max(0, 1 - Math.abs(me.experience - other.experience) / 2)
    );
  }

  // Players look like { confidence, social, sports: { sportId: skill } }.
  function matchScore(me, other, sport) {
    const mine = me.sports[sport];
    const theirs = other.sports[sport];
    if (!mine || !theirs) return null;
    return groupScore(Object.assign({}, me, { experience: mine }), Object.assign({}, other, { experience: theirs }));
  }

  root.FL = root.FL || {};
  root.FL.matchScore = matchScore;
  root.FL.groupScore = groupScore;
})(window);
