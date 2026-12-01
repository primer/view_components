import {expect, test} from '@playwright/test'

const preview = '/rails/view_components/primer'

test('each theme names, describes and activates its own checkbox', async ({page}) => {
  await page.goto(`${preview}/alpha/check_box/with_caption?theme=all`)
  const themes = page.locator('.preview-wrap')
  await expect(themes).toHaveCount(7)

  for (const theme of await themes.all()) {
    const checkbox = theme.getByRole('checkbox')
    await expect(checkbox).toHaveAccessibleName('Jean-Luc Picard')
    await expect(checkbox).toHaveAccessibleDescription('With a caption')
    const localCaption = await checkbox.evaluate(input =>
      input.closest('.preview-wrap')?.contains(input.ariaDescribedByElements?.[0] ?? null),
    )
    expect(localCaption).toBe(true)
    const label = theme.getByText('Jean-Luc Picard', {exact: true})
    await label.click()
    await expect(checkbox).toBeChecked()
    await expect(page.locator('input:checked')).toHaveCount(1)
    await label.click()
    await expect(page.locator('input:checked')).toHaveCount(0)
  }
})

test('a dialog and its preview script both use the invoking theme', async ({page}) => {
  await page.goto(`${preview}/alpha/tooltip/tooltip_with_dialog_moving_focus_to_input?theme=all`)
  const theme = page.locator('.preview-wrap').nth(1)
  await theme.getByRole('button', {name: 'Focus input'}).click()
  const dialog = theme.getByRole('dialog', {name: 'Confirm focus'})
  await dialog.getByRole('button', {name: 'Yes', exact: true}).click()
  await expect(dialog).not.toBeVisible()
  await expect(theme.getByRole('textbox', {name: 'An input'})).toBeFocused()
})

test('Lookbook resolves the validation message and caption in the same theme', async ({page}) => {
  const display = new URLSearchParams({_display: JSON.stringify({theme: 'all'})})
  await page.goto(`/lookbook/preview/primer/alpha/form_control/playground?${display}`)
  const theme = page.locator('.preview-wrap').nth(1)
  const input = theme.getByRole('textbox', {name: 'Best character'})
  await expect(input).toHaveAccessibleDescription('Something went wrong May the force be with you')
  const descriptions = await input.evaluate(el =>
    el.ariaDescribedByElements?.map(node => el.closest('.preview-wrap')?.contains(node)),
  )
  expect(descriptions).toEqual([true, true])
})

test('each SVG use references a symbol in its theme', async ({page}) => {
  await page.goto(`${preview}/alpha/octicon_symbols/default?theme=all`)
  const uses = page.locator('svg use')
  await expect(uses).toHaveCount(7)
  for (const use of await uses.all()) {
    const localSymbol = await use.evaluate(element => {
      const id = element.getAttribute('href')?.slice(1) ?? ''
      return element.closest('.preview-wrap')?.contains(document.getElementById(id))
    })
    expect(localSymbol).toBe(true)
  }
})

test('an individual theme keeps the original control ID', async ({page}) => {
  await page.goto(`${preview}/alpha/check_box/with_caption?theme=dark`)
  await expect(page.locator('.preview-wrap')).toHaveCount(1)
  await expect(page.getByRole('checkbox', {name: 'Jean-Luc Picard'})).toHaveId('my-check-box1')
  await expect(page.locator('html')).toHaveAttribute('data-dark-theme', 'dark')
})
