const modal = document.querySelector('.modal');
document.querySelectorAll('[data-book]').forEach((button) => button.addEventListener('click', () => modal.classList.add('open')));
document.querySelector('.close').addEventListener('click', () => modal.classList.remove('open'));
modal.addEventListener('click', (event) => { if (event.target === modal) modal.classList.remove('open'); });
document.querySelectorAll('.modal-options button').forEach((button) => button.addEventListener('click', () => {
  const service = button.textContent.replace('→', '').trim();
  modal.querySelector('h2').textContent = `${service} starts here.`;
  modal.querySelector('p').textContent = 'This premium booking flow is ready to connect to your FixNora backend.';
  document.querySelector('.modal-options').innerHTML = '<button class="selected">Continue to booking <span>→</span></button>';
}));
