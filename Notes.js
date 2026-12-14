// Runs in JavaScript for Automation. Input is JSON, never executable script.
function dispatch(req) {
  const app = Application('com.apple.Notes')
  const get = (id) => app.notes.byId(id)
  const trash = 'Recently Deleted'
  const check = (n) => {
    if (n.container().name() === trash)
      throw Error('Already in Recently Deleted.')
    if (n.passwordProtected()) throw Error('Locked note. Open in Notes.')
    if (n.shared() || n.attachments.length)
      throw Error('Edit shared notes and attachments in Notes.')
  }
  const read = (n) => {
    check(n)
    return {
      id: n.id(),
      name: n.name(),
      html: n.body(),
      folder: n.container().name(),
      date: n.modificationDate().getTime(),
    }
  }
  switch (req.op) {
    case 'list': {
      const ns = app.notes.whose({ passwordProtected: false })
      const ids = ns.id(),
        names = ns.name(),
        dates = ns.modificationDate()
      const gone = new Set()
      for (const folder of app.folders.whose({ name: trash })())
        for (const id of folder.notes.id()) gone.add(id)
      return ids
        .map((id, i) => ({
          id,
          name: names[i],
          date: dates[i].getTime(),
        }))
        .filter((x) => !gone.has(x.id))
    }
    case 'folders':
      return app
        .folders()
        .filter((f) => f.name() !== trash)
        .map((f) => ({
          name: f.name(),
          ids: f.notes.whose({ passwordProtected: false }).id(),
        }))
    case 'open':
      if (req.id) app.show(get(req.id))
      app.activate()
      return true
    case 'read':
      return read(get(req.id))
    case 'save': {
      let n
      if (!req.id) {
        const f = app.defaultAccount().defaultFolder()
        if (f.shared()) throw Error('Default folder is shared.')
        n = app.Note({ body: req.html })
        f.notes.push(n)
      } else {
        n = get(req.id)
        check(n)
        if (n.body() !== req.base)
          throw Error('Changed in Notes. Copy your edits before reloading.')
        n.body = req.html
      }
      return read(n)
    }
    case 'delete': {
      const n = get(req.id)
      check(n)
      if (
        req.base !== undefined
          ? n.body() !== req.base
          : !req.name ||
            n.name() !== req.name ||
            n.modificationDate().getTime() !== req.date
      )
        throw Error('Note changed. Reload before deleting.')
      app.delete(n)
      return true
    }
    default:
      throw Error('Unknown Notes action')
  }
}
