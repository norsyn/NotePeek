const { chromium } = require('playwright-core'),
  assert = require('node:assert')
;(async () => {
  const b = await chromium.launch({ channel: 'chrome' })
  try {
    const p = await b.newPage({ viewport: { width: 366, height: 508 } })
    const errors = []
    p.on('pageerror', (e) => errors.push(e.message))
    await p.addInitScript(() => {
      let db = [
        {
          name: 'Sample',
          html: '<div><b>Sample</b><br></div><div>Test</div>',
          id: 'a',
          date: Date.now(),
          folder: 'Work',
        },
      ]
      window.webkit = {
        messageHandlers: {
          notes: {
            postMessage: async (x) => {
              switch (x.op) {
                case 'list':
                  window.lists = (window.lists || 0) + 1
                  return db.slice()
                case 'prefs':
                  return {}
                case 'folders':
                  return [{ name: 'Work', ids: db.map((n) => n.id) }]
                case 'read':
                  return db.find((n) => n.id === x.id)
                case 'delete':
                  if (window.denied) throw Error('Denied')
                  db = db.filter((n) => n.id !== x.id)
                  return true
                case 'save':
                  if (window.broken) throw Error('Changed in Notes')
                  let n = db.find((n) => n.id === x.id)
                  if (n && n.html !== x.base) throw Error('stale')
                  if (!n) {
                    n = { id: 'b', date: Date.now(), folder: 'Notes' }
                    db.unshift(n)
                  }
                  n.html = x.html
                  n.name = new DOMParser().parseFromString(
                    x.html,
                    'text/html',
                  ).body.firstElementChild.textContent
                  return n
                default:
                  return true
              }
            },
          },
        },
      }
    })
    p.on('console', (m) => console.log(m.text()))
    p.on('pageerror', console.log)
    await p.goto('file://' + process.cwd() + '/index.html')
    p.setDefaultTimeout(2000)
    await p.evaluate(() => window.appear())
    const click = (s) => p.getByText(s, { exact: true }).first().click(),
      act = (s) => p.getByLabel(s, { exact: true }).click()
    await p.evaluate(() => window.setFloating(['a']))
    await p.getByLabel('Dock Sample').waitFor()
    await p.evaluate(() => window.setFloating([]))
    await p.getByLabel('Float Sample').waitFor()
    await click('Sample')
    assert.equal(await p.locator('.body').innerText(), 'Test')
    await act('Back')
    await click('New Note')
    await p.locator('.title').fill('Hello')
    await p.locator('.body').fill('Gold')
    await p.keyboard.press('Meta+a')
    await act('Formatting')
    for (const [key, cmd] of [
      ['b', 'bold'],
      ['i', 'italic'],
      ['u', 'underline'],
    ]) {
      await p.keyboard.press('Meta+' + key)
      assert.equal(
        await p.evaluate((c) => document.queryCommandState(c), cmd),
        true,
      )
    }
    await click('Pin toolbar')
    await act('Advanced formatting')
    await act('Amber text')
    await act('Close formatting')
    await p.getByText('✓ Saved').waitFor()
    await act('Toggle favorite')
    await act('Back')
    await click('Hello')
    assert.match(await p.locator('.body').innerHTML(), /bf7000|191, 112, 0/i)
    await act('Delete note')
    await click('Delete note')
    await click('New Note')
    await p.locator('.title').fill('Right-click me')
    await p.locator('.body').fill('Cursor test')
    await p.keyboard.press('ArrowLeft')
    await p.locator('.caret').waitFor({ state: 'visible' })
    await act('Back')
    async function contextDelete() {
      await p
        .getByText('Right-click me', { exact: true })
        .click({ button: 'right' })
      await click('Delete Note…')
    }
    await contextDelete()
    await click('Cancel')
    await contextDelete()
    await p.evaluate(() => (window.denied = true))
    await click('Delete note')
    await click('Close')
    await p.evaluate(() => (window.denied = false))
    await contextDelete()
    await click('Delete note')
    await p.getByText('Right-click me').waitFor({ state: 'detached' })
    assert.equal(await p.evaluate(() => window.lists), 1)
    await click('Browse Folders')
    await click('Work')
    await click('Sample')
    await p.evaluate(() => (window.broken = true))
    await p.locator('.body').fill('Unsaved')
    await act('Back')
    await p.getByText('Not saved').waitFor()
    assert.equal(await p.locator('.body').innerText(), 'Unsaved')
    await p.evaluate(() => (window.broken = false))
    await p.reload()
    await p.evaluate(() => window.startPanel('a', 'sage', true))
    await act('Always on top')
    await act('Collapse or expand')
    await act('Collapse or expand')
    await p.locator('.body').fill('[]')
    await p.keyboard.press('End')
    await p.keyboard.press('Space')
    await p.keyboard.insertText('Lunch')
    assert.match(await p.locator('.body').innerText(), /☐ Lunch/)
    await p.evaluate(() => window.flush())
    assert.deepEqual(errors, [])
    console.log('PASS')
  } finally {
    await b.close()
  }
})()
