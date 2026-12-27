const assert = require('node:assert/strict')
const script = require('node:fs').readFileSync('source/TaylorPortal.js','utf8')
const vm = require('node:vm')
function read(cards,body='My Articles',origin='https://rp.tandfonline.com'){
  const elements=cards.map(([id,title,status,check=status])=>({
    innerText:['Submission',id,'Title',title,'Journal','Journal X','Status',status,'Charges','CONTACT'].join('\n'),
    getClientRects:()=>[1],querySelector:()=>({innerText:'Status\n'+check,getClientRects:()=>[1]})
  }))
  const r=vm.runInNewContext(script,{location:{origin,pathname:'/dashboard/'},document:{
    body:{innerText:body},querySelectorAll:selector=>selector.startsWith('li >')?elements:[]
  },getComputedStyle:()=>({visibility:'visible'})})
  return r?JSON.parse(r):null
}
const sample=[['100001','A','Ready to Revise'],['100002','B','With Editor'],['100003','B','Rejected']]
assert.deepEqual(read(sample).papers.map(x=>[x.number,x.title,x.status]),sample)
assert.ok(read([...sample,sample[1]]).error)
assert.ok(read([['100003','B','Rejected','Accepted']]).error)
assert.ok(read([['100003','B','']]).error)
assert.ok(read([],'Sign in to your account').login)
assert.ok(read([]).pending)
assert.equal(read(sample,'My Articles','https://example.org'),null)
console.log('Taylor portal reader tests passed')
const elsevier = require('node:fs').readFileSync('source/ElsevierPortal.js','utf8')
const raw = vm.runInNewContext(elsevier,{location:{origin:'https://track.authorhub.elsevier.com'},document:{body:{innerText:[
 'Track your submission','Article Title','Test A','Detailed Reviewer Activity','Reviews completed: 0',
 'Review invitations accepted: 2','Review invitations sent: 2+','Submission status and date','Under Review',
 'Manuscript Details','Manuscript number: EX-001','Journal: Journal W'
].join('\n')}}})
const p = JSON.parse(raw).paper
assert.deepEqual([p.title,p.status,p.number,p.publication,p.reviewsInvited],['Test A','Under Review','EX-001','Journal W','2+'])
console.log('Elsevier portal reader fixture passed')
