// Same sport required, then skill 50%, confidence 25%, social preference 25%.
// Keep in step with get_matches() in supabase/schema.sql.
(function (root) {
  function socialFit(a, b) {
    if (a === b) return 1;
    return a === "balanced" || b === "balanced" ? 0.5 : 0;
  }

  // Players look like { confidence, social, sports: { sportId: skill } }.
  function matchScore(me, other, sport) {
    const mine = me.sports[sport];
    const theirs = other.sports[sport];
    if (!mine || !theirs) return null;
    return Math.round(
      50 * (1 - Math.abs(mine - theirs) / 4) +
      25 * (1 - Math.abs(me.confidence - other.confidence) / 4) +
      25 * socialFit(me.social, other.social)
    );
  }

  root.FL = root.FL || {};
  root.FL.matchScore = matchScore;
})(window);
