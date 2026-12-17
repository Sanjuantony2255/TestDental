/**
 * Dental Care Clinic & Hospital
 * Universal Sidebar Controller (Desktop Collapse & Mobile Drawer)
 */
(function() {
    function initSidebar() {
        const appSidebar = document.getElementById('appSidebar');
        const sidebarOverlay = document.getElementById('sidebarOverlay');
        const sidebarToggleBtn = document.getElementById('sidebarToggleBtn');
        const sidebarCloseBtn = document.getElementById('sidebarCloseBtn');
        const sidebarCollapseBtn = document.getElementById('sidebarCollapseBtn');
        const appLayout = document.querySelector('.app-layout');

        if (!appSidebar) return;

        // 1. Restore Desktop Minimized / Collapsed state
        const isCollapsed = localStorage.getItem('dental_sidebar_collapsed') === 'true';
        if (isCollapsed) {
            appSidebar.classList.add('collapsed');
            if (appLayout) appLayout.classList.add('sidebar-collapsed');
            if (sidebarCollapseBtn) {
                sidebarCollapseBtn.setAttribute('title', 'Expand Sidebar');
                sidebarCollapseBtn.setAttribute('aria-expanded', 'false');
            }
        } else {
            if (sidebarCollapseBtn) {
                sidebarCollapseBtn.setAttribute('title', 'Minimize Sidebar');
                sidebarCollapseBtn.setAttribute('aria-expanded', 'true');
            }
        }

        // 2. Desktop Collapse / Minimize Toggle Handler
        if (sidebarCollapseBtn) {
            sidebarCollapseBtn.addEventListener('click', (e) => {
                e.preventDefault();
                e.stopPropagation();

                const willCollapse = !appSidebar.classList.contains('collapsed');
                appSidebar.classList.toggle('collapsed', willCollapse);
                if (appLayout) appLayout.classList.toggle('sidebar-collapsed', willCollapse);

                localStorage.setItem('dental_sidebar_collapsed', willCollapse ? 'true' : 'false');
                sidebarCollapseBtn.setAttribute('title', willCollapse ? 'Expand Sidebar' : 'Minimize Sidebar');
                sidebarCollapseBtn.setAttribute('aria-expanded', willCollapse ? 'false' : 'true');

                // Trigger window resize event to let charts or tables adjust
                window.dispatchEvent(new Event('resize'));
            });
        }

        // 3. Mobile / Responsive Drawer Toggle Handler
        function openMobileDrawer() {
            appSidebar.classList.add('open');
            if (sidebarOverlay) {
                sidebarOverlay.classList.add('active');
            }
            document.body.classList.add('drawer-open');
        }

        function closeMobileDrawer() {
            appSidebar.classList.remove('open');
            if (sidebarOverlay) {
                sidebarOverlay.classList.remove('active');
            }
            document.body.classList.remove('drawer-open');
        }

        if (sidebarToggleBtn) {
            sidebarToggleBtn.addEventListener('click', (e) => {
                e.preventDefault();
                e.stopPropagation();
                if (appSidebar.classList.contains('open')) {
                    closeMobileDrawer();
                } else {
                    openMobileDrawer();
                }
            });
        }

        if (sidebarCloseBtn) {
            sidebarCloseBtn.addEventListener('click', (e) => {
                e.preventDefault();
                closeMobileDrawer();
            });
        }

        if (sidebarOverlay) {
            sidebarOverlay.addEventListener('click', () => {
                closeMobileDrawer();
            });
        }

        // Auto-close drawer on mobile when clicking any navigation link
        const navLinks = appSidebar.querySelectorAll('.sidebar-link');
        navLinks.forEach(link => {
            link.addEventListener('click', (e) => {
                const href = link.getAttribute('href');
                const role = getRole();
                if (href === 'accounts.html' && role !== 'admin') {
                    e.preventDefault();
                    showAdminRequiredModal(href);
                    return;
                }
                if (href === 'doctor.html' && !canAccessDoctor()) {
                    e.preventDefault();
                    showAdminRequiredModal(href);
                    return;
                }
                if (window.innerWidth <= 992) {
                    closeMobileDrawer();
                }
            });
        });

        // 4. Role Management: Staff vs All Doctors (No Password) vs Dr. Jeswin (Admin Password)
        const ADMIN_PASSWORD = '118022';

        function getRole() {
            const raw = sessionStorage.getItem('dental_user_role') || 'staff';
            return (raw === 'admin' || raw === 'doctor' || raw === 'staff') ? raw : 'staff';
        }

        function canAccessDoctor() {
            const r = getRole();
            return r === 'admin' || r === 'doctor';
        }

        function getRoleLabel(role) {
            if (role === 'admin') return '👑 Dr. Jeswin';
            if (role === 'doctor') return '🩺 All Doctors';
            return '👤 Staff';
        }

        function showRoleToast(msg, type) {
            let container = document.getElementById('toastContainer');
            if (!container) {
                container = document.createElement('div');
                container.id = 'toastContainer';
                container.className = 'toast-container';
                document.body.appendChild(container);
            }
            const toast = document.createElement('div');
            toast.className = `toast ${type === 'success' ? 'toast-success' : 'toast-error'}`;
            toast.style.cssText = (type === 'success') 
                ? 'background:#0f766e;color:white;padding:0.75rem 1.25rem;border-radius:8px;font-weight:700;margin-top:8px;box-shadow:0 4px 12px rgba(0,0,0,0.15);animation:fadeIn 0.25s ease;'
                : 'background:#dc2626;color:white;padding:0.75rem 1.25rem;border-radius:8px;font-weight:700;margin-top:8px;box-shadow:0 4px 12px rgba(0,0,0,0.15);animation:fadeIn 0.25s ease;';
            toast.textContent = msg;
            container.appendChild(toast);
            setTimeout(() => { toast.remove(); }, 4000);
        }

        function actuallySetRole(role) {
            sessionStorage.setItem('dental_user_role', role);
            try {
                localStorage.removeItem('dental_user_role');
            } catch (_) {}
            applyRoleState();
            window.dispatchEvent(new CustomEvent('dental_role_changed', { detail: { role } }));
        }

        function promptAdminPassword(onSuccess) {
            const existing = document.getElementById('adminPasswordModal');
            if (existing) existing.remove();

            const modal = document.createElement('div');
            modal.id = 'adminPasswordModal';
            modal.style.cssText = 'position:fixed;inset:0;background:rgba(15,23,42,0.65);backdrop-filter:blur(4px);display:flex;align-items:center;justify-content:center;z-index:999999;padding:1rem;';
            modal.innerHTML = `
                <div style="background:white;border-radius:16px;max-width:400px;width:100%;padding:1.75rem;box-shadow:0 20px 25px -5px rgba(0,0,0,0.25);animation:fadeIn 0.2s ease;">
                    <div style="display:flex;align-items:center;gap:12px;margin-bottom:1.25rem;">
                        <div style="width:48px;height:48px;border-radius:50%;background:#fee2e2;color:#dc2626;font-size:1.4rem;display:flex;align-items:center;justify-content:center;flex-shrink:0;">🔒</div>
                        <div>
                            <h3 style="font-size:1.15rem;font-weight:800;color:#0f172a;margin:0 0 2px 0;">Admin Password Required (Dr. Jeswin)</h3>
                            <p style="font-size:0.82rem;color:#64748b;margin:0;">Enter administrator password to access Admin mode.</p>
                        </div>
                    </div>
                    <form id="adminPasswordForm" style="margin:0;">
                        <div style="margin-bottom:1.25rem;">
                            <label style="display:block;font-size:0.75rem;font-weight:700;color:#475569;margin-bottom:6px;text-transform:uppercase;letter-spacing:0.5px;">Password</label>
                            <div style="position:relative;">
                                <input type="password" id="adminPwdInput" placeholder="Enter password" autofocus
                                    style="width:100%;padding:0.75rem 2.5rem 0.75rem 1rem;border:1.5px solid #cbd5e1;border-radius:8px;font-size:1rem;outline:none;box-sizing:border-box;transition:border-color 0.2s;">
                                <button type="button" id="adminPwdToggleVis" style="position:absolute;right:10px;top:50%;transform:translateY(-50%);background:none;border:none;cursor:pointer;color:#64748b;font-size:1rem;padding:0;">👁️</button>
                            </div>
                            <div id="adminPwdError" style="color:#dc2626;font-size:0.8rem;margin-top:6px;display:none;font-weight:600;">Incorrect password. Admin access denied.</div>
                        </div>
                        <div style="display:flex;gap:0.75rem;justify-content:flex-end;">
                            <button type="button" id="adminPwdCancelBtn" style="background:#f1f5f9;color:#475569;border:1px solid #cbd5e1;padding:0.65rem 1.1rem;border-radius:8px;font-weight:600;cursor:pointer;">Cancel</button>
                            <button type="submit" id="adminPwdSubmitBtn" style="background:#0f766e;color:white;border:none;padding:0.65rem 1.3rem;border-radius:8px;font-weight:700;cursor:pointer;">Unlock Admin</button>
                        </div>
                    </form>
                </div>
            `;
            document.body.appendChild(modal);

            const input = document.getElementById('adminPwdInput');
            const errorDiv = document.getElementById('adminPwdError');
            const form = document.getElementById('adminPasswordForm');
            const cancelBtn = document.getElementById('adminPwdCancelBtn');
            const toggleVis = document.getElementById('adminPwdToggleVis');

            setTimeout(() => input.focus(), 50);

            toggleVis.addEventListener('click', () => {
                if (input.type === 'password') {
                    input.type = 'text';
                    toggleVis.textContent = '🙈';
                } else {
                    input.type = 'password';
                    toggleVis.textContent = '👁️';
                }
            });

            cancelBtn.addEventListener('click', () => {
                modal.remove();
            });

            modal.addEventListener('click', (e) => {
                if (e.target === modal) modal.remove();
            });

            form.addEventListener('submit', (e) => {
                e.preventDefault();
                const entered = (input.value || '').trim();
                if (entered === ADMIN_PASSWORD) {
                    modal.remove();
                    actuallySetRole('admin');
                    if (typeof onSuccess === 'function') {
                        onSuccess();
                    }
                    showRoleToast('👑 Admin mode unlocked successfully', 'success');
                } else {
                    errorDiv.style.display = 'block';
                    input.style.borderColor = '#dc2626';
                    input.focus();
                    input.select();
                }
            });
        }

        function setRole(newRole, onSuccess) {
            const targetRole = (newRole === 'admin' || newRole === 'doctor' || newRole === 'staff') ? newRole : 'staff';
            const currentRole = getRole();

            if (targetRole === 'admin' && currentRole !== 'admin') {
                promptAdminPassword(() => {
                    if (typeof onSuccess === 'function') onSuccess();
                });
                return;
            }

            actuallySetRole(targetRole);
            if (targetRole === 'doctor') {
                showRoleToast('🩺 All Doctors mode active (Accounts remain Dr. Jeswin protected)', 'success');
            } else if (targetRole === 'staff') {
                showRoleToast('👤 Switched to Staff mode', 'success');
            }
            if (typeof onSuccess === 'function') {
                onSuccess();
            }
        }

        function renderRoleSwitcher() {
            let roleBox = appSidebar.querySelector('.sidebar-role-container');
            if (!roleBox) {
                roleBox = document.createElement('div');
                roleBox.className = 'sidebar-role-container';
                const nav = appSidebar.querySelector('.sidebar-nav');
                if (nav) {
                    appSidebar.insertBefore(roleBox, nav);
                } else {
                    appSidebar.appendChild(roleBox);
                }
            }
            const current = getRole();
            roleBox.innerHTML = `
                <div class="sidebar-role-label">
                    <span>PORTAL ROLE</span>
                    <span style="opacity:0.9;">${getRoleLabel(current)}</span>
                </div>
                <div class="sidebar-role-toggle">
                    <button type="button" class="role-btn ${current === 'staff' ? 'active' : ''}" data-role="staff" title="Staff intake mode">👤 Staff</button>
                    <button type="button" class="role-btn ${current === 'doctor' ? 'active' : ''}" data-role="doctor" title="All Doctors mode (No Password, Accounts restricted)">🩺 Doctors</button>
                    <button type="button" class="role-btn ${current === 'admin' ? 'active' : ''}" data-role="admin" title="Dr. Jeswin Admin mode (Password required)">👑 Dr. Jeswin</button>
                </div>
            `;
            roleBox.querySelectorAll('.role-btn').forEach(btn => {
                btn.addEventListener('click', (e) => {
                    e.preventDefault();
                    setRole(btn.getAttribute('data-role'));
                });
            });
        }

        function showMobileRolePickerModal() {
            const existing = document.getElementById('mobileRolePickerModal');
            if (existing) existing.remove();
            const current = getRole();
            const modal = document.createElement('div');
            modal.id = 'mobileRolePickerModal';
            modal.style.cssText = 'position:fixed;inset:0;background:rgba(15,23,42,0.6);backdrop-filter:blur(4px);display:flex;align-items:center;justify-content:center;z-index:99999;padding:1rem;';
            modal.innerHTML = `
                <div style="background:white;border-radius:16px;max-width:380px;width:100%;padding:1.35rem;box-shadow:0 20px 25px -5px rgba(0,0,0,0.2);">
                    <h3 style="margin:0 0 0.35rem 0;font-size:1.1rem;font-weight:800;color:#0f172a;">Select Portal Role</h3>
                    <p style="margin:0 0 1rem 0;font-size:0.82rem;color:#64748b;">Doctors see all clinical views except Accounts. Dr. Jeswin requires Admin password for Accounts.</p>
                    <div style="display:flex;flex-direction:column;gap:0.6rem;">
                        <button type="button" class="mobile-pick-role-btn" data-role="doctor" style="text-align:left;padding:0.75rem 0.9rem;border-radius:10px;border:1.5px solid ${current === 'doctor' ? '#0d9488' : '#e2e8f0'};background:${current === 'doctor' ? '#f0fdfa' : '#fff'};cursor:pointer;">
                            <div style="font-weight:800;color:#0f172a;font-size:0.92rem;">🩺 All Doctors (No Password)</div>
                            <div style="font-size:0.76rem;color:#64748b;">Full clinical &amp; doctor queue access except Accounts</div>
                        </button>
                        <button type="button" class="mobile-pick-role-btn" data-role="admin" style="text-align:left;padding:0.75rem 0.9rem;border-radius:10px;border:1.5px solid ${current === 'admin' ? '#0d9488' : '#e2e8f0'};background:${current === 'admin' ? '#eff6ff' : '#fff'};cursor:pointer;">
                            <div style="font-weight:800;color:#0f172a;font-size:0.92rem;">👑 Dr. Jeswin (Admin Password 🔒)</div>
                            <div style="font-size:0.76rem;color:#64748b;">Full access including Accounts &amp; Revenue</div>
                        </button>
                        <button type="button" class="mobile-pick-role-btn" data-role="staff" style="text-align:left;padding:0.75rem 0.9rem;border-radius:10px;border:1.5px solid ${current === 'staff' ? '#f59e0b' : '#e2e8f0'};background:${current === 'staff' ? '#fffbeb' : '#fff'};cursor:pointer;">
                            <div style="font-weight:800;color:#0f172a;font-size:0.92rem;">👤 Staff</div>
                            <div style="font-size:0.76rem;color:#64748b;">Patient Registration, Revisit &amp; Appointments</div>
                        </button>
                    </div>
                    <button type="button" id="closeMobileRoleModalBtn" style="margin-top:0.9rem;width:100%;padding:0.6rem;border-radius:8px;border:1px solid #cbd5e1;background:#f8fafc;color:#475569;font-weight:600;cursor:pointer;">Close</button>
                </div>
            `;
            document.body.appendChild(modal);
            modal.querySelectorAll('.mobile-pick-role-btn').forEach(btn => {
                btn.addEventListener('click', () => {
                    const r = btn.getAttribute('data-role');
                    modal.remove();
                    setRole(r);
                });
            });
            document.getElementById('closeMobileRoleModalBtn').addEventListener('click', () => modal.remove());
            modal.addEventListener('click', (e) => { if (e.target === modal) modal.remove(); });
        }

        function renderMobileRolePill() {
            const mobileBar = document.querySelector('.mobile-top-bar');
            if (!mobileBar) return;
            let pill = mobileBar.querySelector('.mobile-role-pill');
            if (!pill) {
                pill = document.createElement('button');
                pill.type = 'button';
                pill.className = 'mobile-role-pill';
                const actionLink = mobileBar.querySelector('.mobile-action-link');
                if (actionLink) {
                    mobileBar.insertBefore(pill, actionLink);
                } else {
                    mobileBar.appendChild(pill);
                }
                pill.addEventListener('click', showMobileRolePickerModal);
            }
            const role = getRole();
            pill.innerHTML = getRoleLabel(role);
            pill.setAttribute('title', `Active role: ${role}. Tap to switch.`);
        }

        function updateAccountsLinkAccess() {
            const role = getRole();
            const restrictedTargets = [
                {
                    selector: 'a[href="accounts.html"]',
                    locked: role !== 'admin',
                    label: 'Dr. Jeswin Only (Password Protected)',
                    badgeText: '🔒 Dr. Jeswin'
                },
                {
                    selector: 'a[href="doctor.html"]',
                    locked: !canAccessDoctor(),
                    label: 'Switch to All Doctors (No Password) or Dr. Jeswin',
                    badgeText: '🩺 Doctors'
                }
            ];
            restrictedTargets.forEach(item => {
                const linkEl = appSidebar.querySelector(item.selector);
                if (!linkEl) return;
                let badge = linkEl.querySelector('.role-lock-badge');
                if (item.locked) {
                    linkEl.classList.add('role-locked');
                    linkEl.setAttribute('title', item.label);
                    if (!badge) {
                        badge = document.createElement('span');
                        badge.className = 'role-lock-badge';
                        badge.textContent = item.badgeText;
                        linkEl.appendChild(badge);
                    } else {
                        badge.textContent = item.badgeText;
                    }
                } else {
                    linkEl.classList.remove('role-locked');
                    linkEl.removeAttribute('title');
                    if (badge) badge.remove();
                }
            });
        }

        function showAdminRequiredModal(targetHref = 'accounts.html') {
            const existing = document.getElementById('adminRequiredModal');
            if (existing) existing.remove();

            const isDoctorTarget = String(targetHref).includes('doctor');
            const featureName = isDoctorTarget ? 'Doctor Patient Queue &amp; Treatments' : 'Accounts &amp; Revenue';

            const modal = document.createElement('div');
            modal.id = 'adminRequiredModal';
            modal.style.cssText = 'position:fixed;inset:0;background:rgba(15,23,42,0.6);backdrop-filter:blur(4px);display:flex;align-items:center;justify-content:center;z-index:99999;padding:1rem;';
            modal.innerHTML = `
                <div style="background:white;border-radius:16px;max-width:460px;width:100%;padding:1.75rem;text-align:center;box-shadow:0 20px 25px -5px rgba(0,0,0,0.2);">
                    <div style="width:54px;height:54px;border-radius:50%;background:${isDoctorTarget ? '#ccfbf1' : '#fee2e2'};color:${isDoctorTarget ? '#0f766e' : '#dc2626'};font-size:1.75rem;display:flex;align-items:center;justify-content:center;margin:0 auto 1rem;">${isDoctorTarget ? '🩺' : '🔒'}</div>
                    <h3 style="font-size:1.22rem;font-weight:800;color:#0f172a;margin-bottom:0.5rem;">${isDoctorTarget ? 'Doctor Mode Selection' : 'Dr. Jeswin Admin Access Required'}</h3>
                    <p style="font-size:0.9rem;color:#64748b;line-height:1.5;margin-bottom:1.35rem;">${isDoctorTarget
                        ? `Choose <strong>All Doctors (No Password)</strong> to enter treatments &amp; invoices for all doctors, or unlock <strong>Dr. Jeswin</strong> with admin password.`
                        : `Only <strong>Dr. Jeswin (Admin)</strong> can view ${featureName}. Current role: <strong>${getRoleLabel(getRole())}</strong>.`}</p>
                    <div style="display:flex;gap:0.6rem;justify-content:center;flex-wrap:wrap;">
                        ${isDoctorTarget ? `<button type="button" id="modalSwitchDoctorsBtn" style="background:#0d9488;color:white;border:none;padding:0.65rem 1.15rem;border-radius:8px;font-weight:700;cursor:pointer;">🩺 All Doctors (No Password)</button>` : ''}
                        <button type="button" id="modalSwitchAdminBtn" style="background:#1e3a8a;color:white;border:none;padding:0.65rem 1.15rem;border-radius:8px;font-weight:700;cursor:pointer;">👑 Dr. Jeswin (Password)</button>
                        <button type="button" id="modalCloseAdminBtn" style="background:#f1f5f9;color:#475569;border:1px solid #cbd5e1;padding:0.65rem 1rem;border-radius:8px;font-weight:600;cursor:pointer;">Cancel</button>
                    </div>
                </div>
            `;
            document.body.appendChild(modal);

            const docsBtn = document.getElementById('modalSwitchDoctorsBtn');
            if (docsBtn) {
                docsBtn.addEventListener('click', () => {
                    modal.remove();
                    setRole('doctor', () => {
                        window.location.href = targetHref || 'doctor.html';
                    });
                });
            }
            document.getElementById('modalSwitchAdminBtn').addEventListener('click', () => {
                modal.remove();
                setRole('admin', () => {
                    window.location.href = targetHref || 'accounts.html';
                });
            });
            document.getElementById('modalCloseAdminBtn').addEventListener('click', () => {
                modal.remove();
            });
            modal.addEventListener('click', (e) => {
                if (e.target === modal) modal.remove();
            });
        }

        function enforceAccountsPageAccess() {
            const loc = (window.location.pathname || '').toLowerCase();
            const isAccounts = loc.includes('accounts.html') || loc.endsWith('/accounts');
            const isDoctorPage = loc.includes('doctor.html') || loc.endsWith('/doctor');
            if (!isAccounts && !isDoctorPage) {
                return;
            }
            const role = getRole();
            const container = document.querySelector('.app-main-content .container');
            if (!container) return;

            let restrictedCard = document.getElementById('accountsRestrictedCard');
            const pageSections = Array.from(container.children).filter(el =>
                el.id !== 'accountsRestrictedCard' && !el.classList.contains('accounts-view-switcher')
            );
            const isBlocked = isAccounts ? (role !== 'admin') : !canAccessDoctor();

            if (isBlocked) {
                pageSections.forEach(el => {
                    if (el.dataset.roleDisplay === undefined) el.dataset.roleDisplay = el.style.display;
                    el.style.display = 'none';
                });
                if (!restrictedCard) {
                    restrictedCard = document.createElement('div');
                    restrictedCard.id = 'accountsRestrictedCard';
                    restrictedCard.className = 'admin-restricted-view fade-in';
                    container.prepend(restrictedCard);
                }
                restrictedCard.innerHTML = `
                    <div class="restricted-icon">${isDoctorPage ? '🩺' : '🔒'}</div>
                    <h2>${isDoctorPage ? 'Select Doctor Access Mode' : 'Admin Access Restricted (Dr. Jeswin)'}</h2>
                    <p>${isDoctorPage
                        ? 'Enter as <strong>All Doctors (No Password)</strong> to view the patient queue, enter treatments, generate invoices, and mark completed — or unlock <strong>Dr. Jeswin</strong> with admin password.'
                        : 'Only <strong>Dr. Jeswin (Admin Password Protected)</strong> can view Accounts &amp; Revenue details. All Doctors &amp; Staff are restricted from viewing financial reports.'}</p>
                    <div style="display:flex;gap:0.75rem;justify-content:center;flex-wrap:wrap;">
                        ${isDoctorPage ? `
                            <button type="button" id="cardSwitchDoctorsBtn" style="background:#0d9488;color:white;padding:0.65rem 1.25rem;border-radius:8px;font-weight:700;border:none;cursor:pointer;">
                                🩺 All Doctors (No Password)
                            </button>
                        ` : ''}
                        <button type="button" id="cardSwitchAdminBtn" style="background:#1e3a8a;color:white;padding:0.65rem 1.25rem;border-radius:8px;font-weight:700;border:none;cursor:pointer;">
                            👑 Unlock Dr. Jeswin (Admin Password)
                        </button>
                        <a href="index.html" style="background:#f1f5f9;color:#334155;padding:0.65rem 1.25rem;border-radius:8px;font-weight:600;text-decoration:none;border:1px solid #cbd5e1;display:inline-block;">
                            📋 Go to Registration
                        </a>
                    </div>
                `;
                restrictedCard.style.display = 'block';
                const docsCardBtn = document.getElementById('cardSwitchDoctorsBtn');
                if (docsCardBtn) docsCardBtn.addEventListener('click', () => setRole('doctor'));
                document.getElementById('cardSwitchAdminBtn').addEventListener('click', () => setRole('admin'));
            } else {
                if (restrictedCard) restrictedCard.style.display = 'none';
                // Put back each section's own setting: loaders and empty messages must stay hidden.
                pageSections.forEach(el => {
                    if (el.dataset.roleDisplay === undefined) return;
                    el.style.display = el.dataset.roleDisplay;
                    delete el.dataset.roleDisplay;
                });
            }
        }

        function updateDoctorOwnerLabel() {
            const docNameEl = appSidebar.querySelector('.sidebar-doctor-card .doc-name');
            if (docNameEl && (docNameEl.textContent.trim() === 'Attending Doctor' || docNameEl.textContent.trim() === '')) {
                docNameEl.textContent = 'Dr. Jeswin (Owner & Admin)';
            }
        }

        function applyRoleState() {
            renderRoleSwitcher();
            renderMobileRolePill();
            updateAccountsLinkAccess();
            enforceAccountsPageAccess();
            updateDoctorOwnerLabel();
        }

        // Initialize role controller (clean any legacy persistent localStorage role)
        try {
            localStorage.removeItem('dental_user_role');
        } catch (_) {}
        applyRoleState();
        window.addEventListener('storage', (e) => {
            if (e.key === 'dental_user_role') {
                applyRoleState();
            }
        });

        // Close on ESC key
        document.addEventListener('keydown', (e) => {
            if (e.key === 'Escape' && appSidebar.classList.contains('open')) {
                closeMobileDrawer();
            }
        });

        // Handle window resize cleanly
        let resizeTimer;
        window.addEventListener('resize', () => {
            clearTimeout(resizeTimer);
            resizeTimer = setTimeout(() => {
                if (window.innerWidth > 992 && appSidebar.classList.contains('open')) {
                    closeMobileDrawer();
                }
            }, 100);
        });

        // Expose portal API globally
        window.DentalPortal = {
            getRole,
            setRole,
            isAdmin: () => getRole() === 'admin',
            isDoctor: () => getRole() === 'doctor',
            canAccessDoctor
        };
    }

    if (document.readyState === 'loading') {
        document.addEventListener('DOMContentLoaded', initSidebar);
    } else {
        initSidebar();
    }
})();
