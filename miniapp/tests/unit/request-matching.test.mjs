import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import test from 'node:test'
import vm from 'node:vm'
import ts from 'typescript'
function compile(path, dependencies = {}) {
  const exports = {}
  const source = readFileSync(new URL(path, import.meta.url), 'utf8')
  const code = ts.transpileModule(source, {compilerOptions:{module:ts.ModuleKind.CommonJS,target:ts.ScriptTarget.ES2022}}).outputText
  vm.runInNewContext(code, {exports, require: name => {if (!(name in dependencies)) throw new Error(name); return dependencies[name]}})
  return exports
}
const community = compile('../../src/utils/community-name.ts')
const {createRequestMatch, matchesRequest, requestMatchSummary} = compile('../../src/utils/request-matching.ts', {'./community-name':community})
const property = {community:'凤凰花园一期',location:'武汉市江夏区',areaLabel:'藏龙东街',layout:'2室1厅1厨1卫',rentMonthly:1500,status:'available'}
const filter = {location:'凤凰花园1期',layout:'两室一厅',budgetMin:1500,budgetMax:1500}
test('exact custom budget and numeral aliases match; outside budget/layout/location do not', () => {
  assert.equal(matchesRequest(property, filter),true)
  for (const change of [{rentMonthly:1499},{rentMonthly:1501},{layout:'3室1厅'},{community:'凤凰花园二期'}]) assert.equal(matchesRequest({...property,...change}, filter),false)
})
test('never matches rented, drafts, offline or materials, including zero rent handling', () => {
  const any = {location:'',layout:'',budgetMin:0,budgetMax:0}
  assert.equal(matchesRequest({...property,rentMonthly:0},any),true)
  for (const layout of ['不限','户型不限','不限户型']) assert.equal(matchesRequest(property,{...any,layout}),true)
  for (const status of ['rented','draft','offline','published','pending_review']) assert.equal(matchesRequest({...property,status},any),false)
  assert.equal(matchesRequest({...property,isMaterial:true},any),false)
})
test('appointment uses associated community; does not import title/doorplate or customer identity', () => {
  const f = createRequestMatch({requestType:'appointment',location:'完整旧地址',layout:'1室1厅',budgetMin:1000,budgetMax:2000,phone:'private'}, {community:'藏龙星天地'})
  assert.equal(f.location,'藏龙星天地')
  assert.equal('phone' in f,false)
  assert.equal(createRequestMatch({requestType:'general',location:'金融港',budgetMax:2500},{community:'其他'}).location,'金融港')
})
test('empty results retain requirements; explicit clearing yields only available listings', () => {
  const rows = [property,{...property,status:'rented'}]
  const unmatched = {...filter,budgetMax:1000,budgetMin:0}
  assert.equal(rows.filter(p=>matchesRequest(p,unmatched)).length,0)
  assert.equal(unmatched.budgetMax,1000)
  assert.equal(rows.filter(p=>matchesRequest(p,{location:'',layout:'',budgetMin:0,budgetMax:0})).length,1)
  assert.match(requestMatchSummary(filter),/1500–1500元/)
})
test('invalid bounds fail closed; combined shared-room descriptions keep room requirement', () => {
  assert.equal(matchesRequest(property,{...filter,budgetMin:2000}),false)
  assert.equal(matchesRequest(property,{...filter,budgetMin:-1}),false)
  assert.equal(matchesRequest({...property,rentType:'合租',layout:'次卧',wholeLayout:'2室1厅'},{...filter,layout:'合租主卧'}),false)
  assert.equal(matchesRequest({...property,rentType:'合租',layout:'主卧',wholeLayout:'2室1厅'},{...filter,layout:'合租主卧'}),true)
})

test('canvas navigation reset happens before installing the customer filter', () => {
  const source = readFileSync(new URL('../../../admin/src/pages/AdminWorkspacePage.vue',import.meta.url),'utf8')
  const block = source.slice(source.indexOf('const matchCanvasRequest ='),source.indexOf('const showCanvasAvailable =')).replace('const matchCanvasRequest =','exports.matchCanvasRequest =')
  const context = {exports:{},canvasRequestMatch:{value:null},canvasStatusFilter:{value:'all'},properties:{value:[{id:'source',community:'藏龙星天地'}]},createRequestMatch}
  context.canvasPageFilterReset = () => {context.canvasRequestMatch.value=null;context.canvasStatusFilter.value='all'}
  context.navigateCanvasPage = () => context.canvasPageFilterReset()
  vm.runInNewContext(ts.transpileModule(block,{compilerOptions:{target:ts.ScriptTarget.ES2022}}).outputText,context)
  context.exports.matchCanvasRequest({requestType:'appointment',propertyId:'source',location:'旧地址',budgetMin:1500,budgetMax:1500})
  assert.equal(context.canvasRequestMatch.value.location,'藏龙星天地')
  assert.equal(context.canvasStatusFilter.value,'available')
})

test('canvas return from detail keeps matching while page navigation resets ordinary filters', () => {
 const source=readFileSync(new URL('../../../admin/src/pages/AdminWorkspacePage.vue',import.meta.url),'utf8')
 const start=source.indexOf('function backCanvasPage()')
 const block=source.slice(start,source.indexOf('function switchCanvasIdentity',start)).replace('function backCanvasPage()','exports.backCanvasPage = function()')
 const matching={location:'藏龙星天地',layout:'1室',budgetMin:1500,budgetMax:1500}
 const context={exports:{},canvasPageHistory:{value:['properties']},canvasRequestMatch:{value:matching},canvasStatusFilter:{value:'available'},configAudience:{value:'operator'}}
 context.selectConfigPage=()=>{context.canvasRequestMatch.value=null;context.canvasStatusFilter.value='all'}
 vm.runInNewContext(ts.transpileModule(block,{compilerOptions:{target:ts.ScriptTarget.ES2022}}).outputText,context)
 context.exports.backCanvasPage()
 assert.equal(context.canvasRequestMatch.value,matching)
 assert.equal(context.canvasStatusFilter.value,'available')
})
