require('./testPhase3Events')({ phase4: true })
  .catch((error) => { console.error(error); process.exitCode = 1; });
